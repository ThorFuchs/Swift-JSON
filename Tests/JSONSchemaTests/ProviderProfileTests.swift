// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
@testable import JSONSchema

private func document(_ text: String) throws -> JSONSchemaDocument { try JSONSchemaDocument(JSONParser().parse(text)) }

/// `code@path` of every issue, sorted, with `?` for unverified ones.
private func issues(_ profile: JSONSchemaProviderProfile, _ text: String) throws -> [String] {
    let report = try JSONProviderSchema(profile: profile).check(document(text))
    #expect(report.isCompatible == report.issues.isEmpty && !report.truncated)
    return report.issues.map { issue in
        let path = issue.path.map { component in
            switch component {
            case .key(let key): key.string
            case .index(let index): String(index)
            }
        }
        return issue.code.rawValue + (issue.unverified ? "?" : "") + "@" + path.joined(separator: "/")
    }.sorted()
}
/// An object with one member of the given schema, closed as Anthropic requires.
private func closed(_ member: String) -> String {
    #"{"type":"object","properties":{"a":"# + member + #"},"required":["a"],"additionalProperties":false}"#
}

@Test func everySupportedProfileBuildsItsFragment() throws {
    let source = closed(#"{"type":"string","description":"A 🦊"}"#), schema = try document(source)
    let expected: [(JSONSchemaProviderProfile, String)] = [
        (.openAIResponsesFormatV1, #"{"type":"json_schema","name":"n","description":"d","strict":true,"schema":"# + source + "}"),
        (.openAIResponsesFunctionV1, #"{"type":"function","name":"n","description":"d","strict":true,"parameters":"# + source + "}"),
        (.anthropicMessagesFormatV1, #"{"type":"json_schema","schema":"# + source + "}"),
        (.anthropicMessagesToolV1, #"{"name":"n","description":"d","strict":true,"input_schema":"# + source + "}"),
        (.geminiInteractionsFormatV1, #"{"type":"text","mime_type":"application/json","schema":"# + source + "}"),
        (.mcpToolV1, #"{"name":"n","description":"d","inputSchema":"# + source + "}")]
    #expect(expected.map(\.0) == JSONSchemaProviderProfile.supported)
    for (profile, text) in expected {
        let bridge = JSONProviderSchema(profile: profile)
        #expect(profile.isSupported && profile.revision != "unknown" && profile.capabilityCategory != "unknown")
        if profile.isNamed {
            #expect(try String(decoding: bridge.fragmentBytes(schema, name: "n", description: "d"), as: UTF8.self) == text)
            #expect(throws: JSONSchemaProviderFailure.self) { try bridge.fragment(schema) }
        } else {
            #expect(try String(decoding: bridge.fragmentBytes(schema), as: UTF8.self) == text)
            #expect(try JSONWriter().writeString(bridge.fragment(schema)) == text)
            // A name without a place in the request is refused, not dropped.
            #expect(throws: JSONSchemaProviderFailure.self) { try bridge.fragment(schema, name: "n") }
        }
    }
    let unknown = JSONSchemaProviderProfile(rawValue: "anthropic.messages.output-format.v9")
    #expect(!unknown.isSupported && unknown.revision == "unknown" && unknown.provider == "anthropic")
}

@Test func providerNamesFollowEachRule() {
    let long = String(repeating: "a", count: 128)
    let accepted: [(JSONSchemaProviderProfile, [String], [String])] = [
        (.openAIResponsesFunctionV1, ["get_a-1", String(long.prefix(64))], ["", "a.b", String(long.prefix(65)), "ä"]),
        (.anthropicMessagesToolV1, ["get_a-1", long], ["", "a.b", long + "a", "a b"]),
        (.mcpToolV1, ["admin.tools.list", long], ["", "a/b", long + "a", "a,b"])]
    for (profile, good, bad) in accepted {
        #expect(good.allSatisfy(profile.accepts(name:)) && !bad.contains(where: profile.accepts(name:)), "\(profile)")
    }
}

@Test func anthropicRulesFollowTheDocumentation() throws {
    let cases: [(String, [String])] = [
        // Supported.
        (closed(#"{"type":["string","null"],"format":"uri","default":null,"title":"t"}"#), []),
        (closed(#"{"enum":["a",1,true,null]}"#), []), (closed(#"{"const":"a"}"#), []),
        (closed(#"{"type":"array","minItems":1,"items":{"type":"integer"}}"#), []),
        (closed(#"{"description":"d","anyOf":[{"type":"string"},{"type":"null"}]}"#), []),
        (closed(##"{"allOf":[{"$ref":"#/$defs/x"}]}"##).dropLast() + #","$defs":{"x":{"type":"string","pattern":"^(?:a|\\d+)[a-z]{2,3}$"}}}"#, []),
        (#"{"type":"object","additionalProperties":false}"#, []),
        // An optional member needs no entry in `required`.
        (#"{"type":"object","properties":{"a":{"type":"string"}},"additionalProperties":false}"#, []),
        // Documented as refused.
        (#"{"type":"object","properties":{}}"#, ["closedObjectRequired@additionalProperties"]),
        (closed(#"{"type":"object","additionalProperties":{"type":"string"}}"#), ["closedObjectRequired@properties/a/additionalProperties"]),
        (closed(#"{"oneOf":[{"type":"string"}]}"#), ["unsupportedKeyword@properties/a/oneOf", "unverifiedDeclaration?@properties/a"]),
        (closed(#"{"type":"integer","not":{"const":1}}"#), ["unsupportedKeyword@properties/a/not"]),
        (closed(#"{"type":"integer","minimum":1,"multipleOf":2}"#), ["unsupportedKeyword@properties/a/minimum", "unsupportedKeyword@properties/a/multipleOf"]),
        (closed(#"{"type":"array","minItems":2,"maxItems":3,"items":{"type":"string"}}"#), ["unsupportedKeyword@properties/a/maxItems", "unsupportedKeyword@properties/a/minItems"]),
        (closed(#"{"enum":["a",["b"]]}"#), ["unsupportedKeyword@properties/a/enum/1"]), (closed(#"{"const":{}}"#), ["unsupportedKeyword@properties/a/const"]),
        (closed(#"{"type":"string","format":"iri"}"#), ["unsupportedFormat@properties/a/format"]),
        (closed(#"{"type":"string","nullable":true}"#), ["unsupportedKeyword@properties/a/nullable"]),
        (closed(#"{"type":"object","anyOf":[{"type":"null"}],"additionalProperties":false}"#), ["unsupportedCombination@properties/a/anyOf"]),
        (closed(#"{"allOf":[{"type":"string"},{"anyOf":[{"type":"string"}]}]}"#), ["unsupportedCombination@properties/a/allOf/1"]),
        (closed(#"{"allOf":[{"type":"string"},{"type":["integer","null"]}]}"#), ["unsupportedCombination@properties/a/allOf"]),
        (closed("true"), ["booleanSchema@properties/a"]),
        // Accepted without effect, and undocumented.
        (closed(#"{"type":"string","minLength":1,"maxLength":2}"#), ["unenforcedKeyword@properties/a/maxLength", "unenforcedKeyword@properties/a/minLength"]),
        (closed(#"{"type":"string","examples":["a"]}"#), ["unverifiedDeclaration?@properties/a/examples"]),
        (closed(#"{}"#), ["unverifiedDeclaration?@properties/a"]),
        // A member may have the name of a keyword.
        (#"{"type":"object","properties":{"oneOf":{"type":"string"},"additionalProperties":{"type":"string"}},"additionalProperties":false}"#, [])]
    for (schema, expected) in cases {
        #expect(try issues(.anthropicMessagesFormatV1, schema) == expected, "\(schema)")
    }
    // Only a tool needs an object at the root.
    let list = #"{"type":"array","items":{"type":"string"}}"#
    #expect(try issues(.anthropicMessagesFormatV1, list) == [])
    #expect(try issues(.anthropicMessagesToolV1, list) == ["objectRootRequired@"])
}

@Test func anthropicPatternsExcludeWhatTheDocumentationExcludes() throws {
    for (pattern, isSupported) in [(#"^\\d{3}-\\w+$"#, true), (#"^(?:a|b)?$"#, true), (#"\\\\1"#, true), (#"a\\b"#, false), (#"^(?=a)"#, false),
                                   (#"^(?!a)"#, false), (#"(?<=a)b"#, false), (#"(?<!a)b"#, false), (#"(?<n>a)"#, true)] {
        let found = try? issues(.anthropicMessagesFormatV1, closed(#"{"type":"string","pattern":""# + pattern + #""}"#))
        // Syntax that the native engine refuses is a compilation failure before any profile check.
        if let found { #expect(found == (isSupported ? [] : ["unsupportedPattern@properties/a/pattern"]), "\(pattern)") }
        else { #expect(pattern.contains("(?<"), "\(pattern)") }
    }
}

@Test func geminiRulesFollowTheDocumentation() throws {
    let cases: [(String, [String])] = [
        (#"{"type":"object","properties":{"a":{"type":"integer","minimum":1,"maximum":2}}}"#, []),
        (#"{"type":"object","properties":{"a":{"type":["string","null"],"format":"date"}},"additionalProperties":{"type":"string"}}"#, []),
        (#"{"type":"object","additionalProperties":true}"#, []),
        (#"{"type":"array","minItems":2,"maxItems":3,"prefixItems":[{"type":"string"}],"items":{"enum":["a",1],"type":"string"}}"#, []),
        (#"{"anyOf":[{"type":"string"},{"type":"null"}]}"#, []),
        (#"{"type":"string","anyOf":[{"type":"string"}]}"#, ["unenforcedKeyword@anyOf"]),
        (#"{"oneOf":[{"type":"string"},{"type":"null"}]}"#, ["unenforcedKeyword@oneOf"]),
        (#"{"type":"string","minLength":1,"allOf":[{"type":"string"}]}"#, ["unenforcedKeyword@allOf", "unenforcedKeyword@minLength"]),
        (#"{"type":"array","items":{"type":"string"},"uniqueItems":true}"#, ["unenforcedKeyword@uniqueItems"]),
        (#"{"type":"string","pattern":"a","format":"uuid"}"#, ["unsupportedFormat?@format", "unverifiedDeclaration?@pattern"]),
        (#"{"type":["string","integer"]}"#, ["unverifiedDeclaration?@type"]), (#"{"type":"boolean","enum":[true]}"#, ["unverifiedDeclaration?@enum/0"]),
        (##"{"$ref":"#/$defs/x","title":"t","$defs":{"x":{"type":"string"}}}"##, ["unsupportedCombination@$ref"]),
        (#"{"type":"string","x-order":1}"#, ["unverifiedDeclaration?@x-order"])]
    for (schema, expected) in cases { #expect(try issues(.geminiInteractionsFormatV1, schema) == expected, "\(schema)") }
}

@Test func recursionIsJudgedByEachProfile() throws {
    func tree(_ child: String, required: String = "") -> String {
        ##"{"$ref":"#/$defs/n","$defs":{"n":{"type":"object","properties":{"next":"## + child + "}" + required + #","additionalProperties":false}}}"#
    }
    let optional = tree(##"{"$ref":"#/$defs/n"}"##), mandatory = tree(##"{"$ref":"#/$defs/n"}"##, required: #","required":["next"]"#)
    let nullable = tree(##"{"anyOf":[{"$ref":"#/$defs/n"},{"type":"null"}]}"##, required: #","required":["next"]"#)
    let list = tree(##"{"type":"array","items":{"$ref":"#/$defs/n"}}"##, required: #","required":["next"]"#)
    let filled = tree(##"{"type":"array","minItems":1,"items":{"$ref":"#/$defs/n"}}"##, required: #","required":["next"]"#)
    for schema in [optional, mandatory, nullable, list, filled] {
        #expect(try issues(.anthropicMessagesFormatV1, schema).map { $0.prefix { $0 != "@" } } == ["recursiveReference"], "\(schema)")
        #expect(try issues(.geminiInteractionsFormatV1, schema).isEmpty == ([optional, nullable, list].contains(schema)), "\(schema)")
    }
    // The Model Context Protocol allows recursion; only a loop without any value is reported.
    let tool = ##"{"type":"object","properties":{"next":{"$ref":"#"}}}"##
    #expect(try issues(.mcpToolV1, tool) == [])
    let loop = ##"{"type":"object","properties":{"a":{"$ref":"#/$defs/x"}},"$defs":{"x":{"anyOf":[{"$ref":"#/$defs/x"}]}}}"##
    #expect(try issues(.mcpToolV1, loop).map { $0.prefix { $0 != "@" } } == ["nonProductiveReference"])
    // Two uses of one definition are no recursion.
    let shared = ##"{"type":"object","properties":{"a":{"$ref":"#/$defs/x"},"b":{"$ref":"#/$defs/x"}},"additionalProperties":false,"$defs":{"x":{"type":"string"}}}"##
    #expect(try issues(.anthropicMessagesFormatV1, shared) == [])
}

@Test func mcpToolsAllowAllOfJSONSchema() throws {
    #expect(try issues(.mcpToolV1, #"{"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","oneOf":[{"required":["a"]},{"minProperties":2}],"x-local":1,"properties":{"a":true}}"#) == [])
    #expect(try issues(.mcpToolV1, #"{"type":"object","additionalProperties":false}"#) == [])
    #expect(try issues(.mcpToolV1, #"{"properties":{}}"#) == ["objectRootRequired@"])
    #expect(try issues(.mcpToolV1, "true") == ["objectRootRequired@"])
    #expect(try issues(.mcpToolV1, #"{"type":"object","properties":{"r":{"type":"string","x-mcp-header":"Region"}}}"#) == ["unverifiedDeclaration?@properties/r/x-mcp-header"])
}

@Test func newProfilesRefuseExternalReferences() throws {
    let registry = try JSONSchemaRegistry(documents: [JSONSchemaDocument(JSONParser().parse(#"{"type":"string"}"#), retrievalURI: JSONSchemaURI("https://a.test/x"))])
    let schema = try document(closed(#"{"$ref":"https://a.test/x"}"#))
    for profile in JSONSchemaProviderProfile.supported {
        let report = try JSONProviderSchema(profile: profile).check(schema, registry: registry)
        #expect(Set(report.issues.map(\.code)) == [.externalReference], "\(profile)")
    }
}

@Test func newProfilesStayWithinTheirBudgets() throws {
    let schema = try document(closed(#"{"type":"integer","minimum":1,"maximum":2,"title":"abc"}"#))
    for profile in [JSONSchemaProviderProfile.anthropicMessagesFormatV1, .geminiInteractionsFormatV1, .mcpToolV1] {
        for limits in [JSONSchemaProviderLimits(schemaNodes: 1), .init(declarations: 3), .init(metadataBytes: 2)] {
            #expect(throws: JSONSchemaProviderFailure.self) { try JSONProviderSchema(profile: profile, limits: limits).check(schema) }
        }
    }
    var limits = JSONSchemaProviderLimits(); limits.json[.issues] = 1
    let report = try JSONProviderSchema(profile: .anthropicMessagesFormatV1, limits: limits).check(schema)
    #expect(report.issues.count == 1 && report.truncated && !report.isCompatible)
}
