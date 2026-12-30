// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

private func json(_ source: String) throws -> JSON { try JSONParser().parse(source) }
private func document(_ source: String) throws -> JSONSchemaDocument { try JSONSchemaDocument(json(source)) }
private func refusal(_ source: String, removing: Set<String> = []) throws -> String {
    do {
        _ = try JSONStrictSchema(document(source), removing: removing)
        return "accepted"
    } catch let failure as JSONStrictSchemaFailure { return failure.description }
}
private func listed(_ schema: JSONStrictSchema) -> [String] {
    schema.changes.map { change in
        change.kind.rawValue + change.path.map { component in
            switch component {
            case .key(let key): "/" + key.string
            case .index(let index): "/\(index)"
            }
        }.joined()
    }
}

private let note = ##"{"type":"object","properties":{"title":{"type":"string"},"note":{"type":"string","description":"Optional"}},"required":["title"],"additionalProperties":false}"##

@Test func strictSchemaRequiresOptionalPropertiesAndRestoresTheirAbsence() throws {
    let source = try document(note)
    #expect(try !JSONProviderSchema(profile: .openAIResponsesFormatV1).check(source).isCompatible)
    let strict = try JSONStrictSchema(source)
    #expect(strict.original.raw == source.raw)
    #expect(strict.document.raw == (try json(##"{"type":"object","properties":{"title":{"type":"string"},"note":{"anyOf":[{"type":"string","description":"Optional"},{"type":"null"}]}},"required":["title","note"],"additionalProperties":false}"##)))
    #expect(listed(strict) == ["absentAsNull/properties/note"])
    #expect(try JSONProviderSchema(profile: .openAIResponsesFormatV1).check(strict.document).isCompatible)
    #expect(try JSONProviderSchema(profile: .openAIResponsesFunctionV1).check(strict.document).isCompatible)
    #expect(try strict.restore(json(#"{"title":"A","note":null}"#)) == json(#"{"title":"A"}"#))
    #expect(try strict.restore(json(#"{"title":"A","note":"B"}"#)) == json(#"{"title":"A","note":"B"}"#))
}

@Test func strictSchemaRejectsAnswersThatDoNotSatisfyIt() throws {
    let strict = try JSONStrictSchema(document(note))
    for answer in [#"{"title":"A"}"#, #"{"title":null,"note":null}"#, #"{"title":"A","note":1}"#, #"{"title":"A","note":null,"extra":1}"#] {
        #expect(throws: JSONStrictSchemaFailure.self) { _ = try strict.restore(json(answer)) }
    }
}

@Test func strictSchemaLeavesSchemasWithoutOptionalPropertiesAlone() throws {
    // Without an optional property nothing is at stake, so nothing is refused either.
    let source = try document(##"{"type":"object","properties":{"a":{"allOf":[{"type":"integer"},{"minimum":1}]}},"required":["a"],"minProperties":1}"##)
    let strict = try JSONStrictSchema(source)
    #expect(strict.changes.isEmpty && strict.document.raw == source.raw)
    #expect(try strict.restore(json(#"{"a":2}"#)) == json(#"{"a":2}"#))
    #expect(throws: JSONStrictSchemaFailure.self) { _ = try strict.restore(json(#"{"a":0}"#)) }
}

@Test func strictSchemaRestoresAbsenceInsideTheChosenAlternative() throws {
    let strict = try JSONStrictSchema(document(##"""
    {"type":"object","properties":{"item":{"anyOf":[{"$ref":"#/$defs/Book"},{"$ref":"#/$defs/Film"}]}},"required":["item"],"additionalProperties":false,
     "$defs":{"Book":{"type":"object","properties":{"pages":{"type":"integer"},"note":{"type":"string"}},"required":["pages"],"additionalProperties":false},
              "Film":{"type":"object","properties":{"minutes":{"type":"integer"},"note":{"type":"string"}},"required":["minutes"],"additionalProperties":false}}}
    """##))
    #expect(try strict.restore(json(#"{"item":{"pages":3,"note":null}}"#)) == json(#"{"item":{"pages":3}}"#))
    #expect(try strict.restore(json(#"{"item":{"minutes":90,"note":null}}"#)) == json(#"{"item":{"minutes":90}}"#))
    #expect(try strict.restore(json(#"{"item":{"minutes":90,"note":"x"}}"#)) == json(#"{"item":{"minutes":90,"note":"x"}}"#))
}

@Test func strictSchemaRestoresLongListsOfAlternatives() throws {
    let strict = try JSONStrictSchema(document(##"""
    {"type":"object","properties":{"items":{"type":"array","items":{"anyOf":[
       {"type":"object","properties":{"a":{"type":"integer"},"note":{"type":"string"}},"required":["a"],"additionalProperties":false},
       {"type":"object","properties":{"b":{"type":"integer"},"note":{"type":"string"}},"required":["b"],"additionalProperties":false}]}}},"required":["items"],"additionalProperties":false}
    """##))
    func list(_ item: String) -> String { #"{"items":["# + Array(repeating: item, count: 500).joined(separator: ",") + "]}" }
    #expect(try strict.restore(json(list(#"{"b":1,"note":null}"#))) == json(list(#"{"b":1}"#)))
}

@Test func strictSchemaKeepsNullsThatTheOriginalSchemaMeans() throws {
    let strict = try JSONStrictSchema(document(##"""
    {"type":"object","properties":{"id":{"type":["string","null"]},"due":{"type":["string","null"]},"done":{"$ref":"#/$defs/Maybe"},"note":{"type":"string"}},
     "required":["id"],"additionalProperties":false,"$defs":{"Maybe":{"anyOf":[{"type":"boolean"},{"type":"null"}]}}}
    """##))
    #expect(listed(strict) == ["requiredNullable/properties/due", "requiredNullable/properties/done", "absentAsNull/properties/note"])
    #expect(strict.document.raw.objectValue?["properties"]?.objectValue?["due"] == (try json(#"{"type":["string","null"]}"#)))
    #expect(try strict.restore(json(#"{"id":null,"due":null,"done":null,"note":null}"#)) == json(#"{"id":null,"due":null,"done":null}"#))
}

@Test func strictSchemaFollowsArraysAndRecursiveDefinitions() throws {
    let strict = try JSONStrictSchema(document(##"""
    {"type":"object","properties":{"rows":{"type":"array","minItems":1,"items":{"$ref":"#/$defs/Row"}}},"additionalProperties":false,
     "$defs":{"Row":{"type":"object","properties":{"name":{"type":"string"},"child":{"$ref":"#/$defs/Row"}},"required":["name"],"additionalProperties":false}}}
    """##))
    #expect(try JSONProviderSchema(profile: .openAIResponsesFormatV1).check(strict.document).isCompatible)
    #expect(try strict.restore(json(#"{"rows":[{"name":"a","child":{"name":"b","child":null}},{"name":"c","child":null}]}"#))
            == json(#"{"rows":[{"name":"a","child":{"name":"b"}},{"name":"c"}]}"#))
    #expect(try strict.restore(json(#"{"rows":null}"#)) == json("{}"))
    #expect(throws: JSONStrictSchemaFailure.self) { _ = try strict.restore(json(#"{"rows":[]}"#)) }
}

@Test func strictSchemaRemovesOnlyNamedAnnotationsInSchemas() throws {
    let source = ##"{"type":"object","properties":{"x-order":{"type":"string","x-hint":1}},"required":["x-order"],"additionalProperties":false,"x-order":["x-order"]}"##
    let strict = try JSONStrictSchema(document(source), removing: ["x-order"])
    #expect(listed(strict) == ["annotationRemoved/x-order"])
    #expect(strict.document.raw == (try json(##"{"type":"object","properties":{"x-order":{"type":"string","x-hint":1}},"required":["x-order"],"additionalProperties":false}"##)))
    #expect(try strict.restore(json(#"{"x-order":"kept"}"#)) == json(#"{"x-order":"kept"}"#))
    #expect(try refusal(source, removing: ["minimum"]) == "invalidAnnotation")
}

@Test func strictSchemaRefusesDeclarationsTheRewriteCouldAlter() throws {
    func object(_ extra: String, value: String = ##"{"type":"string"}"##) -> String {
        ##"{"type":"object","properties":{"a":\##(value)}\##(extra)}"##
    }
    let cases: [(String, String)] = [
        (object(#","maxProperties":1"#), "unsupportedDeclaration at /maxProperties"),
        (object(#","dependentRequired":{"a":["b"]}"#), "unsupportedDeclaration at /dependentRequired"),
        (object(#","allOf":[{"required":["a"]}]"#), "unsupportedDeclaration at /allOf"),
        (object(#","additionalProperties":{"type":"string"}"#), "unsupportedDeclaration at /additionalProperties"),
        (object(#","anyOf":[{"required":["a"]},{"type":"object"}]"#), "unsupportedDeclaration"),
        (object(#","enum":[{},{"a":"x"}]"#), "unsupportedDeclaration at /enum"),
        (object("", value: ##"{"not":{"type":"null"}}"##), "unsupportedDeclaration at /properties/a/not"),
        (object(##","$defs":{"b":{"$ref":"#/properties/a"}}"##), "unsupportedReference at /$defs/b/$ref")
    ]
    for (source, expected) in cases {
        let actual = try refusal(source)
        #expect(actual == expected, "\(source)")
    }
}

@Test func strictSchemaWorkIsBounded() throws {
    let source = try document(note)
    var limits = JSONLimits.balanced
    limits[.workUnits] = 100
    #expect(throws: (any Error).self) { _ = try JSONStrictSchema(source, limits: limits) }
    let strict = try JSONStrictSchema(source)
    limits[.workUnits] = 5
    #expect(throws: JSONFailure.self) { _ = try strict.restore(json(#"{"title":"A","note":null}"#), limits: limits) }
}

/// A schema and matching values, built together so that the expected answer never comes from the
/// code under test: `sent` writes `null` where `value` leaves a property out.
private struct Sample {
    var schema: String, value: String, sent: String

    static func make(_ depth: Int, using random: inout some RandomNumberGenerator) -> Sample {
        switch depth == 0 ? 0 : Int.random(in: 0...3, using: &random) {
        case 0: return .init(schema: #"{"type":"integer"}"#, value: "7", sent: "7")
        case 1:
            let item = make(depth - 1, using: &random), count = Int.random(in: 0...2, using: &random)
            func list(_ text: String) -> String { "[" + Array(repeating: text, count: count).joined(separator: ",") + "]" }
            return .init(schema: #"{"type":"array","items":\#(item.schema)}"#, value: list(item.value), sent: list(item.sent))
        case 2:
            // Only one alternative is used; a tag keeps the others from matching.
            let count = Int.random(in: 1...3, using: &random), used = Int.random(in: 0..<count, using: &random)
            let options = (0..<count).map { object(depth - 1, tag: $0, using: &random) }
            return .init(schema: #"{"anyOf":[\#(options.map(\.schema).joined(separator: ","))]}"#, value: options[used].value, sent: options[used].sent)
        default: return object(depth - 1, tag: 0, using: &random)
        }
    }

    static func object(_ depth: Int, tag: Int, using random: inout some RandomNumberGenerator) -> Sample {
        var properties = [#""tag":{"type":"string","enum":["t\#(tag)"]}"#], required = [#""tag""#]
        var value = [#""tag":"t\#(tag)""#], sent = value
        for index in 0..<Int.random(in: 0...3, using: &random) {
            let child = make(depth, using: &random)
            properties.append(#""p\#(index)":\#(child.schema)"#)
            let isRequired = Bool.random(using: &random)
            if isRequired { required.append(#""p\#(index)""#) }
            if isRequired || Bool.random(using: &random) {
                value.append(#""p\#(index)":\#(child.value)"#); sent.append(#""p\#(index)":\#(child.sent)"#)
            } else {
                sent.append(#""p\#(index)":null"#)
            }
        }
        return .init(schema: #"{"type":"object","properties":{\#(properties.joined(separator: ","))},"required":[\#(required.joined(separator: ","))],"additionalProperties":false}"#,
                     value: "{" + value.joined(separator: ",") + "}", sent: "{" + sent.joined(separator: ",") + "}")
    }
}

@Test func strictSchemaListsNoRequiredPropertiesExplicitly() throws {
    let empty = #"{"type":"object","properties":{},"additionalProperties":false}"#
    let nested = #"{"type":"object","properties":{"a":\#(empty)},"required":["a"],"additionalProperties":false}"#
    for (source, change, value) in [(empty, "emptyRequiredAdded/required", "{}"),
                                    (nested, "emptyRequiredAdded/properties/a/required", #"{"a":{}}"#)] {
        let strict = try JSONStrictSchema(document(source))
        #expect(listed(strict) == [change])
        for profile in [JSONSchemaProviderProfile.openAIResponsesFormatV1, .openAIResponsesFunctionV1] {
            #expect(try JSONProviderSchema(profile: profile).check(strict.document).isCompatible)
        }
        #expect(try strict.restore(json(value)) == json(value))
    }
    let explicit = try JSONStrictSchema(document(#"{"type":"object","properties":{},"required":[],"additionalProperties":false}"#))
    #expect(explicit.changes.isEmpty)
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Test func strictSchemaRoundTripsGeneratedSchemas() throws {
    var random = SplitMix(state: 20_261_229), adapted = 0
    for _ in 0..<25 {
        let sample = Sample.object(3, tag: 0, using: &random)
        let strict = try JSONStrictSchema(document(sample.schema))
        if !strict.changes.isEmpty { adapted += 1 }
        #expect(try strict.restore(json(sample.sent)) == json(sample.value), "\(sample.schema) \(sample.sent)")
    }
    #expect(adapted > 10)
}
