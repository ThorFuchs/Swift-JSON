// SPDX-License-Identifier: Apache-2.0

/// Turns JSON member names and values into Swift identifiers and literals. All text from
/// the schema reaches the source through these functions, so it cannot become code.
enum SwiftNames {
    private static let keywords: Set<String> = [
        "actor", "any", "as", "associatedtype", "async", "await", "break", "case", "catch", "class", "continue", "default", "defer", "deinit", "do", "else", "enum",
        "extension", "fallthrough", "false", "fileprivate", "for", "func", "guard", "if", "import", "in", "inout", "internal", "is", "let", "nil", "nonisolated",
        "operator", "precedencegroup", "private", "protocol", "public", "repeat", "rethrows", "return", "some", "static", "struct", "subscript", "super", "switch",
        "throw", "throws", "true", "try", "typealias", "var", "where", "while"]
    /// Names with a meaning of their own even in backticks, or taken by a synthesized member.
    private static let takenMembers: Set<String> = ["self", "init", "hashValue", "rawValue", "none", "some"]
    /// Types the generated code uses or that would hide well-known ones.
    static let takenTypes: Set<String> = [
        "Any", "Array", "Bool", "Character", "Codable", "CodingKey", "CodingKeys", "Data", "Date", "Decimal", "Decodable", "Decoder", "Dictionary", "Double", "Encodable",
        "Encoder", "Equatable", "Error", "Float", "Foundation", "Hashable", "Int", "JSON", "JSONNumber", "Never", "Optional", "Protocol", "RawRepresentable", "RawValue",
        "Result", "Self", "Sendable", "Set", "String", "Swift", "Type", "URL", "UUID", "Void"]

    /// Letters and digits, split at anything else and where the case shows a new word:
    /// `HTTPServerURLs` is `HTTP`, `Server` and `URLs`.
    private static func words(_ text: String) -> [String] {
        let scalars = Array(text.unicodeScalars)
        func isLowercase(at index: Int) -> Bool { index < scalars.count && scalars[index].properties.isLowercase }
        var words: [String] = [], current = "", previous: Unicode.Scalar?
        for (index, scalar) in scalars.enumerated() {
            guard scalar != "_", scalar.properties.isXIDContinue, scalar.properties.generalCategory != .connectorPunctuation else {
                if !current.isEmpty { words.append(current); current = "" }
                previous = nil; continue
            }
            if let previous, scalar.properties.isUppercase {
                let endsAcronym = isLowercase(at: index + 1) && !(scalars[index + 1] == "s" && !isLowercase(at: index + 2))
                if !previous.properties.isUppercase || endsAcronym { words.append(current); current = "" }
            }
            current.unicodeScalars.append(scalar)
            previous = scalar
        }
        if !current.isEmpty { words.append(current) }
        return words
    }
    /// No lowercase letters, apart from a plural `s` after at least two others.
    private static func isAcronym(_ word: String) -> Bool {
        let letters = word.count > 2 && word.hasSuffix("s") ? word.dropLast() : word[...]
        return letters.unicodeScalars.allSatisfy { !$0.properties.isLowercase }
    }
    private static func capitalized(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
    private static func startingValid(_ name: String) -> String {
        guard let first = name.unicodeScalars.first else { return "empty" }
        return first.properties.isXIDStart ? name : "_" + name
    }
    /// `first_name` and `first-name` give `firstName`, `URL` gives `url`, `userID` stays.
    static func member(_ key: String) -> String {
        let words = words(key)
        guard let first = words.first else { return key.isEmpty ? "empty" : "value" }
        let start = isAcronym(first) ? first.lowercased() : first.prefix(1).lowercased() + first.dropFirst()
        let name = startingValid(start + words.dropFirst().map(capitalized).joined())
        return takenMembers.contains(name) ? name + "_" : name
    }
    static func type(_ key: String) -> String {
        let name = startingValid(words(key).map(capitalized).joined())
        return name == "empty" ? "Value" : name
    }
    /// The singular of an English plural, for the elements of an array; other names get `Item`.
    static func element(of name: String) -> String {
        if name.hasSuffix("Item") { return name }
        for (plural, singular) in [("Children", "Child"), ("People", "Person"), ("Data", "DataItem"),
                                   ("Series", "SeriesItem"), ("Species", "SpeciesItem"), ("Movies", "Movie"), ("Cookies", "Cookie")] where name.hasSuffix(plural) {
            return name.dropLast(plural.count) + singular
        }
        if name.count > 4, name.hasSuffix("ies") { return name.dropLast(3) + "y" }
        for ending in ["sses", "xes", "ches", "shes"] where name.hasSuffix(ending) { return String(name.dropLast(2)) }
        for ending in ["ss", "us", "is"] where name.hasSuffix(ending) { return name + "Item" }
        return name.count > 2 && name.hasSuffix("s") ? String(name.dropLast()) : name + "Item"
    }
    /// The first of `name`, `name2`, `name3` … that is free. Swift compares identifiers
    /// by canonical equivalence, as `String` does.
    static func unique(_ name: String, in used: inout Set<String>) -> String {
        var result = name, number = 2
        while !used.insert(result).inserted { result = name + String(number); number += 1 }
        return result
    }
    static func isTypeName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.properties.isXIDStart || first == "_" else { return false }
        return name.unicodeScalars.allSatisfy(\.properties.isXIDContinue) && !keywords.contains(name) && !takenTypes.contains(name) && name != "_" && name != "self" && name != "init"
    }
    static func escaped(_ member: String) -> String { keywords.contains(member) ? "`" + member + "`" : member }

    static func literal(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case " "..."~": result.unicodeScalars.append(scalar)
            // Letters stay readable. Everything else, combining marks included, is spelled out.
            case _ where scalar.value > 127 && scalar.properties.isAlphabetic && scalar.properties.canonicalCombiningClass == .notReordered:
                result.unicodeScalars.append(scalar)
            default: result += "\\u{" + String(scalar.value, radix: 16) + "}"
            }
        }
        return result + "\""
    }
    /// Lines for a `///` comment. Every scalar that could end a line does so here.
    static func commentLines(_ text: String) -> [String] {
        text.unicodeScalars.split(omittingEmptySubsequences: false) { $0.value < 32 && $0 != "\t" || $0.value == 127 || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029 }
            .map { String(String.UnicodeScalarView($0)) }
    }
}
