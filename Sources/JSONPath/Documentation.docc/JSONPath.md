# ``JSONPath``

Immutable, bounded RFC 9535 queries over exact Swift-JSON values.

This opt-in library is available since Swift-JSON 1.11.0, not in the 1.10.0 tag. Add JSONPath and JSON to a consumer's product
dependencies and import them explicitly. JSONPath uses the existing JSON model
and private regex runtime; it does not replace JSON Pointer or JSONTransform.

Use Pointer for one known path, Navigation for typed traversal and JSONTransform for a separate ordered transformation language. The CLI query command is Transform, not RFC 9535. Keep repeated occurrences and their normalized paths when identity matters.

## Topics

### Developer tasks

- <doc:DeveloperTasks>
- <doc:LocationInterop>

### Compile and evaluate

- <doc:BoundedQueries>
- ``JSONPathCompiler``
- ``CompiledJSONPath``
- ``JSONPathEvaluator``

### Results and errors

- ``JSONPathMatch``
- ``JSONPathCompilationFailure``
