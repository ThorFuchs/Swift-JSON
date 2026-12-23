// SPDX-License-Identifier: Apache-2.0
/// A structured JSON operation error without a retained rejected payload.
///
/// Resource failures carry the violated metric. Cancellation of the surrounding task
/// is the `cancellation` category with code `cancelled`, so operations whose only
/// failures are their own can declare `throws(JSONFailure)`. Schema compilation and
/// evaluation have their own errors.
public struct JSONFailure: Error, Sendable, Equatable {
    /// A stable classification of the failed operation.
    public struct Category: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
        /// The stable spelling of this value.
        public let rawValue: String
        /// Creates a value from its stable spelling; unknown spellings stay representable.
        /// - Parameter rawValue: The stable spelling, such as a code added by a later release.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The stable spelling.
        public var description: String { rawValue }
        /// The input violates strict JSON syntax or UTF-8 rules.
        public static let syntax = Self(rawValue: "syntax")
        /// The selected value has the wrong JSON kind.
        public static let typeMismatch = Self(rawValue: "typeMismatch")
        /// A required member or value is absent.
        public static let missingValue = Self(rawValue: "missingValue")
        /// Pointer syntax or traversal failed.
        public static let pointer = Self(rawValue: "pointer")
        /// A Patch operation or test failed.
        public static let patch = Self(rawValue: "patch")
        /// A numeric projection cannot satisfy its requested fidelity.
        public static let conversion = Self(rawValue: "conversion")
        /// The options or finite limits are unsupported.
        public static let configuration = Self(rawValue: "configuration")
        /// A finite capacity, work quota or checked counter was exhausted.
        public static let resource = Self(rawValue: "resource")
        /// Valid JSON holds a value that the requested ``JSONInteroperability`` profile excludes.
        public static let interoperability = Self(rawValue: "interoperability")
        /// The surrounding task was cancelled.
        public static let cancellation = Self(rawValue: "cancellation")
    }
    /// A stable machine-readable reason without arbitrary input text.
    public struct Code: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
        /// The stable spelling of this value.
        public let rawValue: String
        /// Creates a value from its stable spelling; unknown spellings stay representable.
        /// - Parameter rawValue: The stable spelling, such as a code added by a later release.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The stable spelling.
        public var description: String { rawValue }
        /// The limit or presentation configuration is unsupported.
        public static let invalidLimits = Self(rawValue: "invalidLimits")
        /// The next admitted unit would exceed an inclusive ceiling.
        public static let limitExceeded = Self(rawValue: "limitExceeded")
        /// Checked resource arithmetic could not represent the attempted usage.
        public static let counterOverflow = Self(rawValue: "counterOverflow")
        /// The input violates strict grammar.
        public static let invalidSyntax = Self(rawValue: "invalidSyntax")
        /// A JSONC block comment has no closing `*/` before EOF; the location is its `/*`.
        public static let unterminatedComment = Self(rawValue: "unterminatedComment")
        /// Input bytes or escaped scalars do not form valid Unicode.
        public static let invalidUTF8 = Self(rawValue: "invalidUTF8")
        /// Two decoded object keys have identical scalar sequences.
        public static let duplicateKey = Self(rawValue: "duplicateKey")
        /// EOF arrived before required syntax or a value completed.
        public static let unexpectedEOF = Self(rawValue: "unexpectedEOF")
        /// Data follows a root without a permitted framing boundary.
        public static let trailingData = Self(rawValue: "trailingData")
        /// The selected value has an unexpected kind.
        public static let wrongKind = Self(rawValue: "wrongKind")
        /// An exact required object key is absent.
        public static let missingMember = Self(rawValue: "missingMember")
        /// A numeric token violates grammar or supported exact-number admission.
        public static let invalidNumber = Self(rawValue: "invalidNumber")
        /// A number is out of range or cannot satisfy the conversion policy.
        public static let inexactConversion = Self(rawValue: "inexactConversion")
        /// The encoded Pointer or URI fragment is malformed.
        public static let invalidPointer = Self(rawValue: "invalidPointer")
        /// An array index violates strict syntax or supported index range.
        public static let invalidIndex = Self(rawValue: "invalidIndex")
        /// A Pointer or Patch target does not exist.
        public static let missingTarget = Self(rawValue: "missingTarget")
        /// A Patch test did not find semantic equality.
        public static let failedTest = Self(rawValue: "failedTest")
        /// A Patch declaration or requested edit is invalid.
        public static let invalidOperation = Self(rawValue: "invalidOperation")
        /// A Merge Patch cannot produce a null object member, because null removes members.
        public static let unrepresentableNull = Self(rawValue: "unrepresentableNull")
        /// A number does not survive IEEE 754 binary64, or lies outside its range, as the profile requires.
        public static let numberBeyondBinary64 = Self(rawValue: "numberBeyondBinary64")
        /// A string or member name holds a Unicode noncharacter that the profile excludes.
        public static let noncharacter = Self(rawValue: "noncharacter")
        /// The document is neither an object nor an array, which the profile requires.
        public static let scalarRoot = Self(rawValue: "scalarRoot")
        /// The surrounding task was cancelled before the operation finished.
        public static let cancelled = Self(rawValue: "cancelled")
    }
    /// The stable error category.
    public let category: Category
    /// The stable machine-readable failure code.
    public let code: Code
    /// An optional location in the admitted source.
    public let location: JSONSourceLocation?
    /// The violated resource policy, when this is a resource failure.
    public let resource: JSONResourceViolation?
    /// Creates bounded structured error fields without retaining a rejected value.
    ///
    /// - Parameters:
    ///   - category: The stable failure category.
    ///   - code: The stable failure reason.
    ///   - location: Optional source/declaration location.
    ///   - resource: Optional structured resource violation.
    public init(_ category: Category, code: Code, location: JSONSourceLocation? = nil,
                resource: JSONResourceViolation? = nil) {
        self.category = category; self.code = code; self.location = location; self.resource = resource
    }

    /// Projects this error into fixed family/code metadata under a separate finite budget.
    /// The original error remains the authority for specialized associated values.
    /// - Parameters:
    ///   - includeLocation: Opt in to available location metadata; no source is inferred.
    ///   - limits: Finite budget for this projection.
    /// - Throws: Projection resource or configuration failure, or task cancellation.
    public func structuredDiagnostic(includeLocation: Bool = false, limits: JSONLimits = .balanced) throws -> JSONStructuredDiagnostic {
        try JSONStructuredDiagnostic.classify(self, includeLocation: includeLocation, limits: limits)
    }
}
extension JSONFailure {
    /// The failure for a cancelled task.
    public static var cancelled: JSONFailure { JSONFailure(.cancellation, code: .cancelled) }
    /// True when the surrounding task was cancelled.
    public var isCancellation: Bool { category == .cancellation }
    /// Throws ``cancelled`` when the current task is cancelled; the typed
    /// counterpart of `JSONFailure.checkCancellation()`.
    ///
    /// - Throws: ``cancelled`` when the task is cancelled.
    public static func checkCancellation() throws(JSONFailure) {
        if Task.isCancelled { throw cancelled }
    }
}
extension Error {
    /// True for a cancelled task, whether reported as `JSONFailure` or `CancellationError`.
    package var isJSONCancellation: Bool {
        if self is CancellationError { return true }
        if let failure = self as? JSONFailure { return failure.isCancellation }
        return false
    }
}
extension Optional where Wrapped == any Error {
    /// True for a present cancellation error.
    package var isJSONCancellation: Bool { self?.isJSONCancellation ?? false }
}
extension JSONFailure {
    /// Runs library work whose failures are all `JSONFailure`s behind a typed boundary.
    ///
    /// Any other error is a library defect: debug builds stop, release builds report
    /// `invalidOperation`.
    @inline(__always) package static func typed<T>(_ body: () throws -> T) throws(JSONFailure) -> T {
        do { return try body() }
        catch let failure as JSONFailure { throw failure }
        catch { throw unexpected(error) }
    }
    /// The async form of ``typed(_:)``.
    @inline(__always) package static func typed<T>(isolation: isolated (any Actor)? = #isolation,
                                                   _ body: () async throws -> T) async throws(JSONFailure) -> T {
        do { return try await body() }
        catch let failure as JSONFailure { throw failure }
        catch { throw unexpected(error) }
    }
    package static func unexpected(_ error: any Error) -> JSONFailure {
        if error is CancellationError { return .cancelled }
        assertionFailure("Library operation threw a non-JSONFailure error: \(error)")
        return JSONFailure(.configuration, code: .invalidOperation)
    }
}
