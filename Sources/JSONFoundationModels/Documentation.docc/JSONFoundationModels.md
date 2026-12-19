# ``JSONFoundationModels``

Exact JSON values and JSON Schema for Apple's Foundation Models framework.

Available since 2.0.0. This module depends on JSON and JSONSchema. Import it
explicitly; nothing is re-exported. The framework half (`GeneratedContent` and
`GenerationSchema` conversions) is compiled only where the FoundationModels
framework exists (macOS, iOS and visionOS 26 or later). The schema profile check
is available on every platform.

Foundation Models exchanges structured output as `GeneratedContent` and
describes it with `GenerationSchema`. Both speak JSON, but the framework keeps
numbers as binary64 and may merge canonically equivalent object keys. This
module crosses that boundary without silent changes:

- `JSON(content)` reads completed generated content as an exact value and
  rejects content that is still streaming.
- `value.generatedContent()` converts an exact value into generated content and
  throws ``JSONGenerationFailure`` with reason `changedValue` instead of handing
  the model a rounded number.
- `GenerationSchema(jsonSchema:)` builds a generation schema from a JSON Schema
  after compiling it and checking it against ``JSONGenerationSchemaProfile``.
- `schema.jsonSchema()` exports the JSON Schema of any `GenerationSchema`, for
  example of a `@Generable` type, so you can validate model output with JSONSchema.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Guided generation

- <doc:GuidedGeneration>
- ``JSONGenerationSchemaProfile``
- ``JSONGenerationFailure``
