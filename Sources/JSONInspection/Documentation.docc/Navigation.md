# Navigation and traversal

Exact, synchronous, bounded exploration of many nodes in one canonical JSON source.

Traversal was the separate JSONNavigation product from Swift-JSON 1.6.0 through 1.x.
Since 2.0 it is part of JSONInspection; core JSON does not re-export it.
One-node reads remain available directly from JSON.

The core JSON module continues to own one-node lookup, exact numbers and keys,
presence and RFC 6901 Pointer. Use ``JSONTraversal`` for deterministic DFS preorder,
physical subtrees and explicitly ordered virtual selections. One call admits the
captured source once and shares its core read-scope meter across all phases.

For one known value use JSON Pointer or a scoped read. For RFC 9535 query occurrences use JSONPath. Navigation owns typed traversal, coverage and bounded collection, not filtering or result transformation.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Exact structural exploration

- <doc:Traversal>
- ``JSONTraversal``
- ``JSONTraversalScope``
- ``JSONTraversalOptions``
- ``JSONScopeOverlapPolicy``

### Observation and coverage

- ``JSONTraversalHit``
- ``JSONTraversalKind``
- ``JSONTraversalAction``
- ``JSONTraversalSummary``
- ``JSONTraversalCompletion``
- ``JSONTraversalCollection``
- ``JSONTraversalFailure``
