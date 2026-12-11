# ``JSONTransform``

Compile the existing exact query dialect and pull bounded native JSON results.

The library was introduced in 1.7.0. Since 1.9.0 it also provides exact source
definitions, successful compile reports and guarded finite indexed selection with
owner-bound positions and explicit completion witnesses. It shares one private compiler
and VM with `swift-json query`; it does not introduce a new interpreter or numeric
authority. Plans are immutable and Sendable. Each synchronous invocation has one
finite cumulative meter and a guarded, non-Sendable execution handle.

Use JSONPath for RFC 9535 occurrence selection rather than translating its syntax into this dialect. Pull output through the guarded scope; nil at EOF and a present JSON null are different. Caller result assembly is not a bounded library collection.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Start an invocation

- <doc:ScopedTransforms>
- ``JSONTransformProgram``
- ``JSONTransformExecution``
- ``JSONTransformOutput``

### Source definitions

- <doc:SourceDefinitions>
- ``JSONTransformProgramDefinition``
- ``JSONTransformDefinitionLimits``
- ``JSONTransformDefinitionFailure``

### Limits and failures

- ``JSONTransformLimits``
- ``JSONTransformFailure``

### Indexed selection

- <doc:IndexedSelection>

- ``JSONTransformSelectionLimits``
- ``JSONTransformSelectionScope``
- ``JSONTransformSelectionPosition``
- ``JSONTransformSelectionCompletion``
- ``JSONTransformSelectionReport``
- ``JSONTransformSelectionFailure``

### Complete transform collection

- <doc:CompleteCollection>
