// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCLIEngine
import JSONFilterRuntime

/// The resource limits profile of a run, as `swift-json --limits`.
public enum JSONCommandLimits: String, Sendable, Hashable, CaseIterable {
    /// Small caps for untrusted input.
    case conservative
    /// The CLI default.
    case balanced
    /// Large caps for trusted, local batch work.
    case offline
}

/// Why a command failed, as the CLI's diagnostic line reports it.
public struct JSONCommandFailure: Error, Sendable, Hashable, CustomStringConvertible {
    /// The failure class; it decides the exit status.
    public enum Category: String, Sendable, Hashable, CaseIterable {
        /// Invalid arguments or options (exit status 2).
        case usage
        /// The query or filter does not compile (exit status 3).
        case compile
        /// The filter failed while running (exit status 5).
        case language
        /// An input is not valid JSON or not usable (exit status 5).
        case input
        /// A resource limit was reached (exit status 6).
        case resource
        /// A named input or output could not be read or written (exit status 7).
        case io
        /// The task was cancelled (exit status 130).
        case cancelled
    }
    /// The failure class.
    public let category: Category
    /// A stable machine-readable code, such as `jsonpath.unexpectedCharacter`.
    public let code: String
    /// The resource metric for a `resource` failure.
    public let metric: String?
    /// The limit that was reached.
    public let limit: UInt64?
    /// The byte offset in the input or query, when known.
    public let byteOffset: UInt64?
    /// The exit status the CLI returns for this failure.
    public let exitStatus: Int32
    /// The CLI's human diagnostic, `swift-json: category: code`, without newline.
    public var description: String { "swift-json: \(category.rawValue): \(code)" }
    init(_ error: CLIError) {
        category = Category(rawValue: error.category.rawValue) ?? .input
        code = error.code; metric = error.metric; limit = error.limit; byteOffset = error.byteOffset
        exitStatus = error.exit
    }
}

/// What one command run produced: exactly what `swift-json` writes to stdout
/// and stderr, its exit status, and the failure behind a non-zero status.
public struct JSONCommandResult: Sendable, Hashable {
    /// The process exit status the CLI returns: 0 for success; 1 for an invalid
    /// document (`validate`), differing documents (`diff --check`), an incompatible schema (`schema provider`) or a
    /// false last value (`query --exit-status`); 4 for no match
    /// (`pointer --allow-missing`, `query --exit-status`); 2 and above for failures.
    public let exitStatus: Int32
    /// The bytes written to standard output.
    public let output: [UInt8]
    /// The bytes written to standard error: diagnostics and `--report=json`.
    public let diagnostics: [UInt8]
    /// Files written with `--output`, by name.
    public let files: [String: [UInt8]]
    /// The failure behind the exit status, or `nil` when the command completed.
    public let failure: JSONCommandFailure?

    /// The output decoded as UTF-8.
    public var outputText: String { String(decoding: output, as: UTF8.self) }
    /// The diagnostics decoded as UTF-8.
    public var diagnosticsText: String { String(decoding: diagnostics, as: UTF8.self) }

    /// Returns this result if the command completed, whatever its exit status.
    /// - Throws: ``failure`` when the command failed.
    @discardableResult
    public func get() throws(JSONCommandFailure) -> JSONCommandResult {
        if let failure { throw failure }
        return self
    }

    /// The output parsed as whitespace-separated JSON values, such as the
    /// one-per-line records of `jsonpath`, `stream` or `query`.
    /// - Throws: A parser failure when the output is not JSON (for example
    ///   rendered HTML or `--raw-output`).
    public func values() throws -> [JSON] {
        var values: [JSON] = []
        var start = 0, index = 0, depth = 0, inString = false, escaped = false
        func flush(_ end: Int) throws {
            let slice = output[start..<end]
            if slice.contains(where: { ![9, 10, 13, 32].contains($0) }) { values.append(try JSONParser().parse(Array(slice))) }
            start = end
        }
        // Split at top-level whitespace between complete values; the parser
        // remains the only authority on each value's grammar.
        while index < output.count {
            let byte = output[index]
            if inString {
                if escaped { escaped = false } else if byte == 92 { escaped = true } else if byte == 34 { inString = false }
            } else if byte == 34 { inString = true }
            else if byte == 91 || byte == 123 { depth += 1 }
            else if byte == 93 || byte == 125 { depth -= 1 }
            else if depth == 0 && [9, 10, 13, 32].contains(byte) { try flush(index + 1) }
            index += 1
        }
        try flush(output.count)
        return values
    }

    /// The matches of a `jsonpath` run: each normalized path with its value.
    /// - Throws: A failure when the output is not `jsonpath` records.
    public func jsonPathMatches() throws -> [JSONCommandMatch] {
        try values().map { record in
            guard case .object(let object) = record, case .string(let path)? = object["path"],
                  let value = object["value"] else { throw JSONFailure(.typeMismatch, code: .wrongKind) }
            return JSONCommandMatch(path: path, value: value)
        }
    }
}

/// One `jsonpath` match: its RFC 9535 normalized path and the selected value.
public struct JSONCommandMatch: Sendable, Hashable {
    /// The normalized path, such as `$['store']['book'][0]`.
    public let path: String
    /// The selected value.
    public let value: JSON
}

extension JSONCommand {
    /// Runs the command on an input document, in-process.
    ///
    /// The input is the command's standard input. The run is bounded by the
    /// limits profile (unless the arguments pass `--limits`) and observes task
    /// cancellation, which ends it with category `cancelled` (exit status 130).
    /// It runs off the caller's actor.
    /// - Parameters:
    ///   - input: The input document's bytes.
    ///   - limits: The resource limits profile.
    /// - Returns: The output, diagnostics and exit status, also for failures.
    @concurrent
    public func run(on input: [UInt8], limits: JSONCommandLimits = .balanced) async -> JSONCommandResult {
        let host = CLIMemoryHost(standardInput: input, files: files)
        let arguments = self.arguments
        let (status, failure) = CLIEngine.invoke(host: host, defaultProfile: limits.rawValue) { _ in (arguments, admitted: false) }
        return JSONCommandResult(exitStatus: status, output: host.standardOutput, diagnostics: host.standardError,
                                 files: host.writtenFiles, failure: failure.map(JSONCommandFailure.init))
    }

    /// Runs the command on UTF-8 text, like the byte overload.
    /// - Parameters:
    ///   - text: The input document as text.
    ///   - limits: The resource limits profile.
    /// - Returns: The output, diagnostics and exit status, also for failures.
    @concurrent
    public func run(on text: String, limits: JSONCommandLimits = .balanced) async -> JSONCommandResult {
        await run(on: Array(text.utf8), limits: limits)
    }
}
