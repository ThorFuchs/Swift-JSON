# ``JSONCodeGen``

Swift `Codable` types for a JSON Schema, or for data.

Available since 2.2.0. This module depends on JSON and JSONSchema. Import it
explicitly; nothing is re-exported. ``JSONSwiftGenerator`` turns a
`JSONSchemaDocument` into the text of one Swift file. For data without a schema,
infer one first with `JSONSchemaInference`. The command `swift-json types` does both.

## Topics

### Developer tasks

- <doc:DeveloperTasks>
- <doc:GeneratingTypes>

### Swift source

- ``JSONSwiftGenerator``
- ``JSONSwiftOptions``
