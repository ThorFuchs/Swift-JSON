# ``JSONSchemaDSL``

Typed authored Draft 2020-12 declarations, with the existing engine as authority.

## Overview

Schemas are typed components with SwiftUI-style modifiers. Each modifier returns a
changed copy, and ``JSONSchemaRepresentable/document(limits:)`` emits an ordinary
JSONSchemaDocument:

```swift
let schema = try JSONObjectSchema {
    JSONProperty("name", required: true) { JSONStringSchema().minLength(1) }
    JSONProperty("email") { JSONStringSchema().format(.email) }
}
.additionalProperties(false)
.document()
```

A component only offers the keywords that fit its type, so `JSONStringSchema().minItems(1)`
does not compile. ``JSONAnySchema`` offers every keyword without a `type`, and
``JSONSchemaComponent/keyword(_:_:)`` preserves any other keyword exactly.

Only JSONSchemaCompiler interprets dialects, references and vocabulary requirements.
Only JSONSchemaValidator produces instance verdicts and evaluation annotations.
Compilation is separate from document admission. Properties infer no requiredness,
defaults never mutate instances, format stays annotation by default, and references
resolve only through the existing explicit offline registry. No DSL validator exists.

Authored callbacks and staging are trusted and unmetered. One finite finalization
ledger continues through JSONSchemaDocument admission; it is not a staging/RSS or
whole-pipeline cumulative-accounting promise.

Use the DSL to author declarations, then compile and validate with JSONSchema. It does not infer schema semantics or change reference policy.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Authoring and evaluation
- <doc:AuthoredSchemas>
- ``JSONSchemaRepresentable``
- ``JSONSchemaComponent``
- ``JSONSchemaKeywords``

### Typed components
- ``JSONObjectSchema``
- ``JSONProperty``
- ``JSONArraySchema``
- ``JSONStringSchema``
- ``JSONStringFormat``
- ``JSONNumberSchema``
- ``JSONIntegerSchema``
- ``JSONBooleanSchema``
- ``JSONNullSchema``

### Untyped and composed schemas
- ``JSONAnySchema``
- ``JSONReference``
- ``JSONAllOf``
- ``JSONAnyOf``
- ``JSONOneOf``
- ``JSONBooleanLiteralSchema``
- ``JSONRawSchema``

### Keyword groups
- ``JSONStringKeywords``
- ``JSONNumericKeywords``
- ``JSONArrayKeywords``
- ``JSONObjectKeywords``
