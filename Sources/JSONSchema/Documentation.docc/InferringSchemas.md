# Infer a schema from data

Derive a first JSON Schema from documents or records that have none.

``JSONSchemaInference`` reads sample values and returns a ``JSONSchemaDocument``. Each
element you pass is one sample, so a list of records is described as one record:

```swift
import JSON
import JSONSchema

let records = try JSONParser().parse(#"[{"id":1,"tag":"a"},{"id":2,"tag":null}]"#).arrayValue ?? []
let schema = try JSONSchemaInference.infer(from: records)
let plan = try JSONSchemaCompiler().compile(schema)
precondition(try JSONSchemaValidator().validate(records[0], against: plan).isValid)
```

For a single document, pass an array that holds it. Records that arrive over time, such
as the values of a streaming sequence, are read one by one and not kept.

## What the schema says

Every sample is valid against the schema. It states the kinds at each place, the members
in order of appearance, and which members every object had. It cannot know what you
intended: a member that was present by chance is required. Read the schema and loosen or
tighten it before you publish it.

Numbers count as `integer` only when each was written without fraction and exponent, so
prices such as `10.0` stay `number`.

## State more

``JSONSchemaInferenceOptions`` adds further statements:

```swift
var options = JSONSchemaInferenceOptions()
options.closesObjects = true   // additionalProperties: false
options.detectsFormats = true  // format: date-time, date, uuid, uri, email
options.enumLimit = 8          // enum for up to eight repeated strings
let strict = try JSONSchemaInference.infer(from: records, options: options)
```

``JSONSchemaInferenceOptions/enumLimit``, ``JSONSchemaInferenceOptions/includesBounds``
and ``JSONSchemaInferenceOptions/exampleLimit`` copy values from the samples into the
schema. Leave them off when the data is confidential and the schema is not.

## Limits

All samples and the schema share the work and memory limits of
``JSONSchemaInferenceOptions/limits``. Memory grows with the schema, not with the number
of samples. If the schema itself exceeds a limit, inference throws; it never returns a
shortened schema.
