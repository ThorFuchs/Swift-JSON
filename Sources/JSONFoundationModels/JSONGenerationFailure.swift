// SPDX-License-Identifier: Apache-2.0
import JSON

/// A structured failure at the boundary between exact JSON values and Foundation Models.
///
/// The failure never retains caller text, generated text or the framework's own error.
/// Resource failures and cancellation (`JSONFailure.cancelled`) propagate unchanged.
public struct JSONGenerationFailure: Error, Sendable, Equatable, CustomStringConvertible {
    /// A stable machine-readable reason; unknown spellings stay representable.
    public struct Reason: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
        /// The stable spelling of this value.
        public let rawValue: String
        /// Creates a value from its stable spelling.
        /// - Parameter rawValue: The stable spelling, such as a reason added by a later release.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// The stable spelling.
        public var description: String { rawValue }
        /// Generated content is still streaming; only completed content converts.
        public static let incompleteContent = Self(rawValue: "incompleteContent")
        /// The framework representation would change the exact JSON value, for example
        /// by rounding a number to binary64 or by merging canonically equivalent keys.
        public static let changedValue = Self(rawValue: "changedValue")
        /// The framework rejected the JSON text or the schema declaration.
        public static let frameworkRejected = Self(rawValue: "frameworkRejected")
        /// The schema uses a keyword or shape outside the generation schema profile.
        public static let unsupportedSchema = Self(rawValue: "unsupportedSchema")
        /// A `$ref` is not a local `#/$defs/Name` reference to an object definition.
        public static let invalidReference = Self(rawValue: "invalidReference")
        /// Local references form a cycle.
        public static let cyclicReference = Self(rawValue: "cyclicReference")
        /// A `$defs` entry is never referenced.
        public static let unusedDefinition = Self(rawValue: "unusedDefinition")
    }

    /// The stable failure reason.
    public let reason: Reason
    /// The schema declaration path of the first problem; empty for value failures.
    public let location: [JSONLocationComponent]

    /// Creates a failure.
    /// - Parameters:
    ///   - reason: The stable failure reason.
    ///   - location: The schema declaration path, or empty for value failures.
    public init(_ reason: Reason, location: [JSONLocationComponent] = []) {
        self.reason = reason; self.location = location
    }

    /// The reason followed by the location as an RFC 6901 pointer, if any.
    public var description: String {
        guard !location.isEmpty else { return reason.rawValue }
        var pointer = ""
        for component in location {
            switch component {
            case .key(let key):
                pointer += "/"
                for character in key.string {
                    switch character {
                    case "~": pointer += "~0"
                    case "/": pointer += "~1"
                    default: pointer.append(character)
                    }
                }
            case .index(let index): pointer += "/\(index)"
            }
        }
        return "\(reason.rawValue) at \(pointer)"
    }
}
