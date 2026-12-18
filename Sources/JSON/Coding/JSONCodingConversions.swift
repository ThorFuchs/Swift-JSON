// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
extension JSONCodingOptions {
    /// True when member names pass through unchanged, so containers skip conversion.
    @inline(__always) package var usesDefaultKeys: Bool {
        if case .useDefaultKeys = keyStrategy { return true }
        return false
    }
    /// The JSON member name for a model name; one work unit per input byte.
    package func jsonName(_ name: String, meter: inout JSONWorkMeter) throws -> String {
        switch keyStrategy {
        case .useDefaultKeys: return name
        case .snakeCase:
            try meter.work(UInt64(name.utf8.count))
            return JSONKeyCase.snake(name)
        case .custom(let encode, _): return encode(name)
        }
    }
    /// The model name for a JSON member name; one work unit per input byte.
    package func modelName(_ name: String, meter: inout JSONWorkMeter) throws -> String {
        switch keyStrategy {
        case .useDefaultKeys: return name
        case .snakeCase:
            try meter.work(UInt64(name.utf8.count))
            return JSONKeyCase.camel(name)
        case .custom(_, let decode): return decode(name)
        }
    }
    /// The configured text for a non-finite value, or nil when non-finite values fail.
    package func nonFiniteText<T: BinaryFloatingPoint>(_ value: T) -> String? {
        guard case .convertToString(let positive, let negative, let nan) = nonFiniteFloats else { return nil }
        if value.isNaN { return nan }
        return value < 0 ? negative : positive
    }
    /// The non-finite value a configured text stands for, or nil.
    package func nonFiniteValue<T: BinaryFloatingPoint>(_ text: String, as type: T.Type) -> T? {
        guard case .convertToString(let positive, let negative, let nan) = nonFiniteFloats else { return nil }
        if text == positive { return .infinity }
        if text == negative { return -.infinity }
        if text == nan { return .nan }
        return nil
    }
    /// True when strings may stand for non-finite numbers.
    @inline(__always) package var readsNonFiniteText: Bool {
        if case .convertToString = nonFiniteFloats { return true }
        return false
    }
}
/// Foundation's camelCase and snake_case member name conversions.
package enum JSONKeyCase {
    /// `camelCase` to `snake_case`: a word starts at each uppercase letter, and an
    /// uppercase run followed by a lowercase letter ends before its last letter
    /// (`imageURLValue` becomes `image_url_value`).
    package static func snake(_ name: String) -> String {
        let characters = Array(name)
        guard !characters.isEmpty else { return name }
        var words: [Range<Int>] = []
        var wordStart = 0
        var search = 1
        let end = characters.count
        while let upper = (search..<end).first(where: { characters[$0].isUppercase }) {
            words.append(wordStart..<upper)
            search = upper
            guard let lower = (search..<end).first(where: { characters[$0].isLowercase }) else {
                wordStart = search
                search = end
                break
            }
            if lower == upper + 1 {
                wordStart = upper
            } else {
                words.append(upper..<(lower - 1))
                wordStart = lower - 1
            }
            search = lower + 1
        }
        words.append(wordStart..<end)
        return words.map { String(characters[$0]).lowercased() }.joined(separator: "_")
    }
    /// `snake_case` to `camelCase`; leading and trailing underscores are kept, and a
    /// name without inner underscores is unchanged.
    package static func camel(_ name: String) -> String {
        guard let first = name.firstIndex(where: { $0 != "_" }) else { return name }
        var last = name.index(before: name.endIndex)
        while last > first && name[last] == "_" { name.formIndex(before: &last) }
        let core = name[first...last]
        let components = core.split(separator: "_")
        guard components.count > 1 else { return name }
        let joined = ([components[0].lowercased()] + components.dropFirst().map { $0.capitalized }).joined()
        return String(name[..<first]) + joined + String(name[name.index(after: last)...])
    }
}
/// A member name written and read unchanged under every key strategy.
package struct JSONVerbatimKey: CodingKey {
    package let stringValue: String
    package var intValue: Int? { nil }
    package init(_ string: String) { stringValue = string }
    package init?(stringValue: String) { self.init(stringValue) }
    package init?(intValue: Int) { nil }
}
/// String-keyed dictionaries keep their keys under key strategies, as in Foundation:
/// the keys are data, not member names of a model.
package protocol JSONVerbatimKeyedEncodable { func encodeVerbatimKeys(to encoder: any Swift.Encoder) throws }
package protocol JSONVerbatimKeyedDecodable { static func decodeVerbatimKeys(from decoder: any Swift.Decoder) throws -> Self }
extension Dictionary: JSONVerbatimKeyedEncodable where Key == String, Value: Encodable {
    package func encodeVerbatimKeys(to encoder: any Swift.Encoder) throws {
        var container = encoder.container(keyedBy: JSONVerbatimKey.self)
        for (key, value) in self { try container.encode(value, forKey: JSONVerbatimKey(key)) }
    }
}
extension Dictionary: JSONVerbatimKeyedDecodable where Key == String, Value: Decodable {
    package static func decodeVerbatimKeys(from decoder: any Swift.Decoder) throws -> Self {
        let container = try decoder.container(keyedBy: JSONVerbatimKey.self)
        var result: [String: Value] = [:]
        for key in container.allKeys { result[key.stringValue] = try container.decode(Value.self, forKey: key) }
        return result
    }
}
