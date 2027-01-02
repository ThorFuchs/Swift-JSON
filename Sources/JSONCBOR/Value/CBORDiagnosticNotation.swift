// SPDX-License-Identifier: Apache-2.0
// Original implementation of the diagnostic notation of RFC 8949, section 8.
import JSON

extension CBOR: CustomStringConvertible {
    /// The diagnostic notation of RFC 8949, section 8, for logs, tests and errors.
    ///
    /// ```
    /// {1: 2, 3: -7, -2: h'65ed', "at": 1(1363896240)}
    /// ```
    ///
    /// It looks like JSON with additions: bytes as `h'…'`, tags as `number(content)`,
    /// `undefined`, `simple(number)`, `NaN` and `Infinity`. Floating-point values always
    /// have a point or an exponent. There is no parser for it.
    public var description: String {
        var output = ""
        Self.append(self, to: &output)
        return output
    }
    private static func append(_ item: CBOR, to output: inout String) {
        switch item {
        case .integer(let integer): output += integer.description
        case .bytes(let bytes):
            output += "h'"
            for byte in bytes { output += byte < 16 ? "0" : ""; output += String(byte, radix: 16) }
            output += "'"
        case .text(let text): output += JSON.string(text).description
        case .array(let items):
            output += "["
            for (index, item) in items.enumerated() { if index > 0 { output += ", " }; append(item, to: &output) }
            output += "]"
        case .map(let map):
            output += "{"
            for (index, entry) in map.enumerated() {
                if index > 0 { output += ", " }
                append(entry.key, to: &output); output += ": "; append(entry.value, to: &output)
            }
            output += "}"
        case .tagged(let tag, let content): output += "\(tag)("; append(content, to: &output); output += ")"
        case .float(let value):
            output += value.isNaN ? "NaN" : value.isInfinite ? (value < 0 ? "-Infinity" : "Infinity") : value.description
        case .simple(let simple): output += simple.description
        }
    }
}
extension CBORSimpleValue: CustomStringConvertible {
    /// The diagnostic notation: `null`, or `simple(99)` for an unassigned value.
    public var description: String {
        switch self {
        case .false: "false"
        case .true: "true"
        case .null: "null"
        case .undefined: "undefined"
        default: "simple(\(rawValue))"
        }
    }
}
extension CBORMap: CustomStringConvertible {
    /// The diagnostic notation of the map.
    public var description: String { CBOR.map(self).description }
}
