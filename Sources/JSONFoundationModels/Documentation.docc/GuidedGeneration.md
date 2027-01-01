# Exact values for guided generation

Use one JSON Schema contract for the model, for validation and for your own data.

## Overview

Write the schema once, for example with JSONSchemaDSL, and use it three ways:
as the `GenerationSchema` the model generates against, as a compiled
JSONSchema plan that validates what comes back, and as documentation.

```swift
import FoundationModels
import JSON
import JSONSchema
import JSONFoundationModels

let document = try JSONSchemaDocument(JSONParser().parse("""
{"type": "object",
 "properties": {"name": {"type": "string"}, "minutes": {"type": "integer", "minimum": 1}},
 "required": ["name", "minutes"], "additionalProperties": false}
"""))
let generationSchema = try GenerationSchema(jsonSchema: document)
let plan = try JSONSchemaCompiler().compile(document)

let session = LanguageModelSession()
let response = try await session.respond(to: "A quick pasta recipe",
                                          schema: generationSchema)
let recipe = try JSON(response.content)
let result = try plan.validate(recipe)
```

### The generation profile

A schema can be valid Draft 2020-12 and still contain declarations that guided
generation ignores, such as `pattern` or `oneOf`. ``JSONGenerationSchemaProfile``
admits only declarations with a generation meaning and names the first
declaration outside it. The profile check runs on every platform, so you can
test schemas on Linux servers and in CI.

### Values the framework would change

`GeneratedContent` keeps numbers as binary64. Converting a JSON value with
`generatedContent()` writes it, lets the framework read it, reads the
framework's representation back and compares the two exact values. A value such
as `9007199254740993` or a 30-digit decimal throws ``JSONGenerationFailure``
with reason `changedValue` instead of reaching the model rounded.

### Other services

A `@Generable` type can also describe the answer of a service with strict schemas. Its optional
properties and Apple's `x-order` have to be rewritten for that, which `JSONStrictSchema` in
JSONSchema does and undoes:

```swift
let declared = try JSONSchemaDocument(Recipe.generationSchema.jsonSchema())
let strict = try JSONStrictSchema(declared, removing: ["x-order"])
// Send strict.document, then read the completed answer:
let recipe = try strict.restore(answer).generable(Recipe.self)
```

### Generable types

`JSON(generable:)` reads the generated content of any `@Generable` value, and
`json.generable(Recipe.self)` creates one from an exact value. The JSON Schema
of a `@Generable` type is `Recipe.generationSchema.jsonSchema()`.
