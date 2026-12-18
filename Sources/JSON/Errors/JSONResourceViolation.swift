// SPDX-License-Identifier: Apache-2.0
/// The subsystem that owns an operation report or resource failure.
public struct JSONOperationDomain: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
    /// The stable spelling of this value.
    public let rawValue: String
    /// Creates a value from its stable spelling; unknown spellings stay representable.
    /// - Parameter rawValue: The stable spelling, such as a code added by a later release.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// The stable spelling.
    public var description: String { rawValue }
    /// General value admission, traversal or construction.
    public static let core = Self(rawValue: "core")
    /// Strict UTF-8 parsing.
    public static let parsing = Self(rawValue: "parsing")
    /// Strict UTF-8 writing.
    public static let writing = Self(rawValue: "writing")
    /// Native Codable encoding or decoding.
    public static let coding = Self(rawValue: "coding")
    /// Pointer admission or navigation.
    public static let pointer = Self(rawValue: "pointer")
    /// Offline schema admission or compilation.
    public static let schemaCompilation = Self(rawValue: "schemaCompilation")
    /// Schema instance evaluation.
    public static let schemaEvaluation = Self(rawValue: "schemaEvaluation")
    /// Native bounded regex work.
    public static let regex = Self(rawValue: "regex")
    /// Staged Patch work.
    public static let patch = Self(rawValue: "patch")
    /// Pull-stream parsing or framing.
    public static let streaming = Self(rawValue: "streaming")
}

/// The finite metric that prevented an operation from progressing.
///
/// On counter overflow, `attemptedUsage` is nil and `overflow` is true.
public struct JSONResourceViolation: Sendable, Equatable, Codable {
    /// The subsystem owning these counts or this resource failure.
    public let domain: JSONOperationDomain
    /// The resource identifier whose ceiling was exceeded.
    public let metric: JSONResourceMetric
    /// The inclusive configured ceiling for the violated metric.
    public let limit: UInt64
    /// The rejected usage, or nil when checked counter arithmetic overflowed.
    public let attemptedUsage: UInt64?
    /// Whether the attempted usage could not be represented without overflow.
    public let overflow: Bool
    package init(domain: JSONOperationDomain, metric: JSONResourceMetric, limit: UInt64,
                 attemptedUsage: UInt64?, overflow: Bool = false) {
        self.domain = domain; self.metric = metric; self.limit = limit
        self.attemptedUsage = attemptedUsage; self.overflow = overflow
    }
}
