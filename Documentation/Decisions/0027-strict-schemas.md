# ADR 0027: Rewriting optional properties for strict schemas

- Status: accepted for 2.3.0

## Context

OpenAI's strict output and strict tools demand that every declared property is required. A
`@Generable` type with an optional property, or any schema with one, does not fit.
`JSONProviderSchema` reports that and changes nothing (ADR 0007). Every client then writes the
same rewrite: make the property required, allow `null`, and remove that `null` from the answer.
The way back is easy to get wrong. An earlier client did not look inside `anyOf` and refused
valid answers.

## Decision

1. `JSONStrictSchema` in JSONSchema does the rewrite when a caller asks for it.
   `JSONProviderSchema` stays a check that never rewrites.
2. `null` means "absent" only for a property that did not accept `null` before. The validator
   decides that, not a look at the spelling of `type`. Where the original schema accepts `null`,
   an answer with `null` keeps it.
3. The way back follows the compiled plans of both schemas, through `properties`, `items`,
   `anyOf` and `$ref`. In `anyOf` the first alternative that accepts the value decides. The
   result is checked against the original schema.
4. A schema with an optional property and a declaration that depends on which members are present
   is refused with its location, for example `maxProperties`, `dependentRequired` or `allOf`.
5. Annotations are removed only when the caller names them and only if they start with `x-`.
   Foundation Models writes `x-order`, which OpenAI does not know.
6. An object with an empty `properties` and no `required` gets `required: []`. The strict
   profiles ask for the keyword, and an empty list changes no verdict. Tools without parameters
   look like this.

## Consequences

- One declared schema serves Apple's framework, OpenAI and validation.
- The rewrite needs no Apple framework, so Linux tests cover it.
- An optional property that also accepts `null` cannot be left out by the service. The answer
  then contains `null`, which the original schema allows.
