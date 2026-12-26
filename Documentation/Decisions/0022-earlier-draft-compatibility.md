# ADR 0022: Opt-in behavior from earlier drafts

- Status: accepted for 2.2.0

## Context

Swift-JSON processes Draft 2020-12 only. Two optional files of the official
JSON-Schema-Test-Suite test more: `dependencies-compatibility` (the Draft 7
`dependencies` keyword in a 2020-12 schema) and `cross-draft` (a 2020-12 schema
that references a Draft 7 or Draft 2019-09 schema, which must then be read under that
draft). Real schemas do both: many published schemas are Draft 7, and newer schemas
reference them. Today both fail: `dependencies` is ignored and another `$schema` is a
compilation failure.

## Decision

1. `JSONSchemaOptions.compatibility` is a `JSONSchemaCompatibility` option set, empty by
   default. A new stored property keeps the existing initializer unchanged.
2. `.legacyDependencies` evaluates `dependencies` in 2020-12 and 2019-09 resources: an
   array entry asserts like `dependentRequired`, a schema entry applies like
   `dependentSchemas` and contributes evaluated properties. Issues name `dependencies`.
3. `.historicDialects` recognizes the official identifiers of Draft 7 and Draft 2019-09 in
   `$schema` (with or without an empty fragment) at a resource root. The resource is read
   under that draft: keywords it does not define are ignored there, Draft 7 applies
   `dependencies` and ignores the siblings of `$ref`.
4. What this library would read differently from the named draft fails compilation with
   the `dialect` category instead of being guessed: an array-form `items`,
   `$recursiveRef` and `$recursiveAnchor` (2019-09), and an `$id` beside a Draft 7 `$ref`.
   A nested `$schema` may only repeat the dialect in effect.
5. The meta-schemas of the earlier drafts are not bundled or retrieved. A historic
   resource must also satisfy the Draft 2020-12 meta-schema, which accepts every Draft 7
   and 2019-09 keyword this library applies.

## Consequences

- Default behavior, budgets and the offline rule are unchanged; the option only adds.
- Draft 7 and 2019-09 support is a subset. Schemas with array-form `items` or recursive
  references stay refused, so a caller never gets a verdict based on a misreading.
- Bowtie's harness can enable both options, so its optional score includes these files.
