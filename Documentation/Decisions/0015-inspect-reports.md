# ADR 0015: `inspect` reports

- Status: accepted for 2.1.0 (issue #162)

## Context

JSONInspection can describe the rows of an array and the nodes of a document, but
only in Swift. The CLI had no way to look at an unknown document. A report that
counts kinds is easily mistaken for a schema, and a report on part of a document for
a report on all of it.

## Decision

1. `swift-json inspect shape` reports one array, `inspect structure` a document or
   subtree. `--at` takes a JSON Pointer, and `structure` writes JSON Pointers, so
   output and input of the commands fit together.
2. Each run writes one object with `version: 1` and a `coverage` member that is
   always present. Within version 1 members are only added.
3. `--max-rows`, `--max-depth` and `--max-nodes` take a deterministic prefix. Reaching
   one is a successful, incomplete report. The resource limits of the invocation
   still fail with exit 6 and no output.
4. Reports carry counts and names of what was seen, no `required` or `type`
   keywords. Schema inference is its own feature (#183).
5. The commands run JSONInspection on the invocation's ledger. The ledger is lent to
   the read scope and returned afterwards, also on failure. The document is not
   admitted a second time, because the parser already charged it.

## Consequences

- `structure` holds the whole report in memory. Large documents need `--max-depth`,
  `--max-nodes` or a larger limits profile.
- The public JSONInspection API and its accounting do not change.
