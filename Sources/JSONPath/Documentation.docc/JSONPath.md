# ``JSONPath``

Immutable, bounded RFC 9535 queries over exact Swift-JSON values.

This opt-in library is a Swift-JSON 1.11 development candidate, not an API
available in the 1.10.0 tag. Add JSONPath and JSON to a consumer's product
dependencies and import them explicitly. JSONPath uses the existing JSON model
and private regex runtime; it does not replace JSON Pointer or JSONTransform.

## Topics

### Compile and evaluate

- <doc:BoundedQueries>
- ``JSONPathCompiler``
- ``CompiledJSONPath``
- ``JSONPathEvaluator``

### Results and errors

- ``JSONPathMatch``
- ``JSONPathCompilationFailure``
