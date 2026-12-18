# ``JSONBridges``

Foundation interop for exact JSON values.

This module depends only on JSON and Foundation. Import both modules explicitly; there
is no re-export and no automatic core conformance. JSON's own parser and writer stay
the serialization authority: the bridge converts values, it does not parse or write.

Since 2.0 the numeric projections (`Double(jsonNumber:policy:)`,
`FixedWidthInteger.init(jsonNumber:)`, `Decimal(jsonNumber:policy:)`) live in the
core JSON module.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Converting Foundation objects

- <doc:FoundationInterop>
- ``JSON/JSON/init(foundationObject:limits:)``
- ``JSON/JSON/foundationObject(limits:)``
