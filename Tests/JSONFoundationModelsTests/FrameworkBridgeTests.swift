// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationModels) && os(macOS)
import Foundation
import FoundationModels
import JSON
import JSONFoundationModels
import JSONSchema
import Testing

// These tests use Apple's own types and need no model: nothing here asks for a response.

@available(macOS 26.0, *)
@Generable private struct Ingredient: Equatable {
    var name: String
    var grams: Int?
}

@available(macOS 26.0, *)
@Generable private enum Course: String {
    case starter, main, dessert
}

@available(macOS 26.0, *)
@Generable private struct Recipe {
    @Guide(description: "Display name") var name: String
    @Guide(.range(1...600)) var minutes: Int
    var rating: Double
    var vegan: Bool
    var course: Course
    var note: String?
    @Guide(.minimumCount(1), .maximumCount(3)) var ingredients: [Ingredient]
}

@available(macOS 26.0, *)
@Generable private enum Step {
    case bake(Baking)
    case wait(Waiting)
}

@available(macOS 26.0, *)
@Generable private struct Baking {
    var degrees: Int
    var remark: String?
}

@available(macOS 26.0, *)
@Generable private struct Waiting {
    var minutes: Int
    var remark: String?
}

@available(macOS 26.0, *)
@Generable private struct Plan {
    var steps: [Step]
}

private let pasta = #"{"name":"Pasta","minutes":12,"rating":4.5,"vegan":true,"course":"main","ingredients":[{"name":"Flour","grams":200},{"name":"Salt"}]}"#

private func json(_ source: String) throws -> JSON { try JSONParser().parse(source) }

@available(macOS 26.0, *)
@Test func generableTypesReadAndWriteExactValues() throws {
    let recipe = try json(pasta).generable(Recipe.self)
    #expect(recipe.name == "Pasta" && recipe.minutes == 12 && recipe.rating == 4.5 && recipe.vegan)
    #expect(recipe.course == .main && recipe.note == nil)
    #expect(recipe.ingredients == [Ingredient(name: "Flour", grams: 200), Ingredient(name: "Salt", grams: nil)])
    let written = try JSON(generable: recipe)
    #expect(try JSONSchemaCompiler().compile(JSONSchemaDocument(Recipe.generationSchema.jsonSchema())).validate(written).isValid)
    #expect(try written.generable(Recipe.self).ingredients == recipe.ingredients)
}

@available(macOS 26.0, *)
@Test func generatedContentKeepsOrRefusesEveryValue() throws {
    for source in [pasta, "[]", "{}", "null", "true", "5", "0", "-3", "4.5", #""text""#, #"["é","e\u0301","🦊"]"#, #"{"n":[0,-1,0.1,1e3]}"#] {
        let value = try json(source)
        #expect(try JSON(value.generatedContent()) == value, "\(source)")
    }
    for source in ["9007199254740993", "0.1000000000000000000000000001"] {
        #expect(throws: JSONGenerationFailure(.changedValue)) { _ = try json(source).generatedContent() }
    }
}

@available(macOS 26.0, *)
@Test func unfinishedContentIsRefused() throws {
    let content = try GeneratedContent(json: #"{"name":"Pas"#)
    #expect(!content.isComplete)
    #expect(throws: JSONGenerationFailure(.incompleteContent)) { _ = try JSON(content) }
}

@available(macOS 26.0, *)
@Test func generationSchemaKeepsTheRulesOfAProfiledSchema() throws {
    let source = try json(##"""
    {"type":"object","title":"Recipe","properties":{
       "name":{"type":"string","description":"Display name"},"minutes":{"type":"integer","minimum":1,"maximum":600},
       "course":{"type":"string","enum":["starter","main"]},"steps":{"type":"array","minItems":1,"maxItems":2,"items":{"type":"string"}}},
     "required":["name","minutes","course","steps"],"additionalProperties":false,"x-order":["name","minutes","course","steps"]}
    """##)
    let exported = try JSONSchemaCompiler().compile(JSONSchemaDocument(GenerationSchema(jsonSchema: source).jsonSchema()))
    #expect(try exported.validate(json(#"{"name":"A","minutes":5,"course":"main","steps":["x"]}"#)).isValid)
    for broken in [#"{"name":"A","minutes":0,"course":"main","steps":["x"]}"#, #"{"name":"A","minutes":5,"course":"soup","steps":["x"]}"#,
                   #"{"name":"A","minutes":5,"course":"main","steps":[]}"#, #"{"name":"A","minutes":5,"course":"main"}"#] {
        #expect(try !exported.validate(json(broken)).isValid, "\(broken)")
    }
}

@available(macOS 26.0, *)
@Test func strictSchemaOfAGenerableTypeRestoresItsAnswer() throws {
    let strict = try JSONStrictSchema(JSONSchemaDocument(Recipe.generationSchema.jsonSchema()), removing: ["x-order"])
    for profile in [JSONSchemaProviderProfile.openAIResponsesFormatV1, .openAIResponsesFunctionV1] {
        let compatibility = try JSONProviderSchema(profile: profile).check(strict.document)
        #expect(compatibility.isCompatible, "\(compatibility.issues)")
    }
    let answer = try json(#"{"name":"Pasta","minutes":12,"rating":4.5,"vegan":true,"course":"main","note":null,"ingredients":[{"name":"Flour","grams":200},{"name":"Salt","grams":null}]}"#)
    let restored = try strict.restore(answer)
    #expect(restored == (try json(pasta)))
    #expect(try restored.generable(Recipe.self).ingredients.last == Ingredient(name: "Salt", grams: nil))
}

@available(macOS 26.0, *)
@Test func strictSchemaOfAGenerableUnionRestoresTheChosenCase() throws {
    let steps = [Step.bake(Baking(degrees: 180, remark: nil)), .wait(Waiting(minutes: 5, remark: "covered"))]
    let written = try JSON(generable: Plan(steps: steps))
    let strict = try JSONStrictSchema(JSONSchemaDocument(Plan.generationSchema.jsonSchema()), removing: ["x-order"])
    // The service writes the missing remark as null.
    let text = try String(decoding: JSONWriter().write(written), as: UTF8.self)
    #expect(!text.contains("null"), "\(text)")
    let sent = try json(text.replacingOccurrences(of: #""degrees":180"#, with: #""degrees":180,"remark":null"#))
    #expect(sent != written)
    let restored = try strict.restore(sent)
    #expect(restored == written)
    guard case .bake(let baking) = try restored.generable(Plan.self).steps.first else { Issue.record("wrong case"); return }
    #expect(baking.degrees == 180 && baking.remark == nil)
}
#endif
