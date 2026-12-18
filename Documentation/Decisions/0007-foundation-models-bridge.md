# ADR 0007: Foundation Models bridge product

- Status: accepted by the maintainer on 2026-12-18 (2.0 re-triage: bridge in 2.0 final)
- Tracking: [#179](https://github.com/ThorFuchs/Swift-JSON/issues/179), part of the 2.0 API wave [#180](https://github.com/ThorFuchs/Swift-JSON/issues/180)

## Context

Apple's Foundation Models framework exchanges structured output as
`GeneratedContent` and describes it with `GenerationSchema`. Both are JSON
underneath, but the framework keeps numbers as binary64 and may merge canonically
equivalent keys, and it silently ignores JSON Schema keywords it does not
support. The 1.x spike (`feat/jf1-foundation-models-compatibility`, JF1–JF4.2)
verified the APIs and these losses natively.

## Decision

1. **Own product.** `JSONFoundationModels` depends on JSON and JSONSchema; core
   never imports it. The framework half is compiled only under
   `canImport(FoundationModels)` on macOS, iOS and visionOS and is available from
   the 26 releases; the rest of the product builds everywhere.
2. **Exact or nothing.** Export writes the value, lets the framework build
   `GeneratedContent`, reads the framework's JSON back and compares exact values;
   a difference throws `JSONGenerationFailure` (`changedValue`). Import parses
   only completed content, strictly, under caller limits.
3. **A named profile.** `JSONGenerationSchemaProfile` (version 1, from the spike's
   native matrix) admits only declarations with a generation meaning: closed
   objects, arrays, strings with `enum`, numbers with bounds, booleans, `title`,
   `description`, `x-order` and acyclic local `$ref`s to object `$defs`.
   `GenerationSchema(jsonSchema:)` compiles the schema, checks the profile and lets
   the framework decode it. The check runs on Linux, so server code and CI can test
   schemas meant for devices.
4. **Fixed failures.** `JSONGenerationFailure` has an open `Reason` and a
   declaration path; it never retains generated text or framework errors. Resource
   failures and cancellation pass through unchanged.

## Consequences

- One schema (for example from JSONSchemaDSL) drives generation and validation.
- The spike's metadata policies, structural-equivalence proof and reports stay out
  of the product; reports follow the 2.0 statistics shape when needed.
- The framework half is only compiled on Apple CI (`apple` lane).
