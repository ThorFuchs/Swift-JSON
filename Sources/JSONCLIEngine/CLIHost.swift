// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFilterRuntime

/// The engine's only window to the outside world. The `swift-json` executable
/// plugs in a POSIX host (descriptors, files, stdout/stderr); the public
/// `JSONCommands` library plugs in ``CLIMemoryHost``. Commands never touch the
/// process or the file system themselves, so both run the same code and print
/// the same bytes.
package protocol CLIHost: AnyObject {
    /// Opens a named input; `-` is standard input.
    func openInput(_ path: String) throws -> any CLIByteSource
    /// Opens standard output (`destination == nil`) or a staged destination that
    /// becomes visible only when ``CLIByteSink/finish(inputs:context:)`` succeeds.
    func openOutput(destination: String?, overwrite: Bool, inputs: [String]) throws -> any CLIByteSink
    /// Best-effort, bounded hand-off of already finished diagnostic bytes.
    func writeDiagnostics(_ bytes: [UInt8])
}

/// A bounded byte producer. The engine charges every returned byte.
package protocol CLIByteSource: AnyObject {
    /// Returns between 1 and `maximum` bytes, or `nil` at the end of input.
    func read(maximum: Int, context: inout CLIJobContext) throws -> [UInt8]?
}

/// A byte consumer fed through ``CLISinkTransfer``.
package protocol CLIByteSink: AnyObject {
    /// Accepts a prefix of `bytes[range]` and returns its length, or `nil` when
    /// the sink is not ready yet and the transfer should retry.
    func write(_ bytes: [UInt8], range: Range<Int>, context: inout CLIJobContext) throws -> Int?
    /// Commits the output. Standard output has nothing left to commit.
    func finish(inputs: [String], context: inout CLIJobContext) throws
}

/// In-memory host: named inputs come from a dictionary, standard input from a
/// byte array, and everything written is captured. Used by `JSONCommands` and
/// by tests; it performs no file or process I/O.
package final class CLIMemoryHost: CLIHost {
    package let standardInput: [UInt8]?
    package let files: [String: [UInt8]]
    package fileprivate(set) var standardOutput: [UInt8] = []
    package fileprivate(set) var standardError: [UInt8] = []
    package fileprivate(set) var writtenFiles: [String: [UInt8]] = [:]
    package init(standardInput: [UInt8]?, files: [String: [UInt8]] = [:]) {
        self.standardInput = standardInput; self.files = files
    }
    package func openInput(_ path: String) throws -> any CLIByteSource {
        if path == "-" {
            guard let standardInput else { throw CLIError(.io, "openInput") }
            return MemorySource(standardInput)
        }
        guard let bytes = writtenFiles[path] ?? files[path] else { throw CLIError(.io, "openInput") }
        return MemorySource(bytes)
    }
    package func openOutput(destination: String?, overwrite: Bool, inputs: [String]) throws -> any CLIByteSink {
        if let destination { try checkDestination(destination, overwrite: overwrite, inputs: inputs) }
        return MemorySink(host: self, destination: destination, overwrite: overwrite)
    }
    package func writeDiagnostics(_ bytes: [UInt8]) { standardError.append(contentsOf: bytes) }
    fileprivate func checkDestination(_ path: String, overwrite: Bool, inputs: [String]) throws {
        guard path != "-" else { throw CLIError(.io, "openStaging") }
        if files[path] != nil || writtenFiles[path] != nil {
            guard overwrite else { throw CLIError(.io, "outputExists") }
        }
        if inputs.contains(path) { throw CLIError(.io, "inputOutputCollision") }
    }
    private final class MemorySource: CLIByteSource {
        private let bytes: [UInt8]
        private var offset = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }
        func read(maximum: Int, context: inout CLIJobContext) throws -> [UInt8]? {
            try context.work()
            guard offset < bytes.count, maximum > 0 else { return nil }
            let end = min(bytes.count, offset + maximum)
            defer { offset = end }
            return Array(bytes[offset..<end])
        }
    }
    private final class MemorySink: CLIByteSink {
        private unowned let host: CLIMemoryHost
        private let destination: String?
        private let overwrite: Bool
        private var staged: [UInt8] = []
        init(host: CLIMemoryHost, destination: String?, overwrite: Bool) {
            self.host = host; self.destination = destination; self.overwrite = overwrite
        }
        func write(_ bytes: [UInt8], range: Range<Int>, context: inout CLIJobContext) throws -> Int? {
            try context.checkpoint()
            if destination == nil { host.standardOutput.append(contentsOf: bytes[range]) }
            else { staged.append(contentsOf: bytes[range]) }
            return range.count
        }
        func finish(inputs: [String], context: inout CLIJobContext) throws {
            guard let destination else { return }
            try host.checkDestination(destination, overwrite: overwrite, inputs: inputs)
            host.writtenFiles[destination] = staged; staged = []
        }
    }
}
