# ADR 0021: Examples for a schema on the command line

- Status: accepted for 2.2.0 (issue #163)

## Context

JSONSchemaExamples can construct a value for a schema and certify it with the validator.
The command line had no access to it. A generator that finds nothing has several possible
reasons, and only one of them says something about the schema.

## Decision

1. `swift-json schema example` writes the bare value, so that it can be piped. Exit 0
   means that the validator accepted exactly this value. `--provenance` wraps it with the
   verdict and what is needed to repeat the run.
2. `--seed` also selects the varied profile of the generator. Without it the minimal
   profile is used, which a seed would not change. There is no option for the profile.
3. The seed is text in the provenance, because it can exceed 2^53.
4. The codes `schemaExample.unsatisfiable`, `schemaExample.unsupportedFeature` and
   `schemaExample.searchExhausted` are distinct. An exhausted search is a resource
   failure, exit 6: more attempts may help, and it is no statement about the schema.
5. Formats are not asserted by default, as in `validate`. `--assert-formats` turns
   assertion on for compiling and validating.
6. Generation runs on the ledger of the command, so `--limits` and `--report` cover it.
   The generator got package entry points for this; its public API is unchanged.

## Consequences

- The options of a `schema` form are now checked against the command table, for every form.
- The generator constructs text only for the format `email`. With `--assert-formats` other
  formats usually end in an exhausted search. Adding formats changes the generator version.
