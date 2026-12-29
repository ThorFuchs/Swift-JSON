# ``JSONCBOR``

CBOR (RFC 8949) with the limits, errors and exact numbers of Swift-JSON.

Available since 2.3.0. This module depends on JSON only. Import it explicitly; nothing
is re-exported. ``CBOR`` is a value close to the wire format: it keeps integers and
floating-point values apart and holds byte strings, tags and keys of any kind. Convert it
to and from `JSON`, or encode `Codable` models with ``CBOR/Encoder`` and
``CBOR/Decoder``. The commands `swift-json cbor encode` and `cbor decode` do the same for files.

## Topics

### Developer tasks

- <doc:DeveloperTasks>
- <doc:WorkingWithCBOR>

### Values

- ``CBOR``
- ``CBORInteger``
- ``CBORMap``
- ``CBORTag``
- ``CBORSimpleValue``

### Reading and writing

- ``CBORParser``
- ``CBORParsingOptions``
- ``CBORWriter``
- ``CBORWritingOptions``

### Converting to and from JSON

- ``CBORToJSONOptions``
- ``CBORFromJSONOptions``
