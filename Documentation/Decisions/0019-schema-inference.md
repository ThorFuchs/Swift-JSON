# ADR 0019: Inferring a JSON Schema from data

- Status: accepted for 2.2.0 (issue #183)

## Context

Many documents have no schema. `JSONShapeInspector` and `inspect shape` count what one
array contains but write no schema (ADR 0015). Generating Swift types (#184) needs a
schema as its input, whether someone wrote it or it comes from data.

## Decision

1. `JSONSchemaInference.infer(from:options:)` is part of JSONSchema and returns a
   `JSONSchemaDocument`, the type the compiler takes. It accepts a sequence or an
   asynchronous sequence of samples; one document is a sequence of one.
2. Every sample is valid against the result, also with format assertion. Formats are
   detected with the recognizers that later assert them. Two choices are stricter than
   the specification: `1.0` is `number` although JSON Schema counts it as an integer,
   because its writer chose a fraction, and a `uri` needs `://`, because `note:x` is a
   valid URI.
3. Several kinds at one place become a `type` array, never `anyOf`. Its order is fixed,
   so the order of the records does not change the schema. Members keep the order in
   which they first appeared.
4. By default the schema holds names and kinds only. `enum`, bounds and examples copy
   values from the data and are separate options, all off. An `enum` needs strings that
   repeat, twice on average, and yields to a detected format.
5. Arrays share one `items` schema. `prefixItems` is used on request only, up to a
   length, and only where every array has the same length.
6. Samples are not retained. Work is cumulative over all samples, value bounds such as
   `nodes` and `maxDepth` apply per sample, and memory follows the size of the schema.
   A schema over the limits fails; it is never shortened.
7. `swift-json schema infer` reads records from any number of inputs, one sample each.
   It has no option for the elements of a root array, because
   `stream array FILE | schema infer` does that.

## Consequences

- Objects used as dictionaries produce one property per key. Detecting them would be a
  guess, so it is left to the reader of the schema.
- The schema of an object nests two levels per level of data. Data near `maxDepth` can
  therefore need a higher limit for its schema.
