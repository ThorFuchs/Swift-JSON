# Historical graph qualification

This page records the original NAV11 package-only directed simple graph over two explicitly selected
physical arrays in one canonical document. Applications could not import the experimental types.
The existing public array evidence, snapshots, tree and sparse table interfaces
remain unchanged; this page is a scope notice rather than an available graph API.

IDs are decoded-scalar-exact strings from explicitly named direct members. The
experiment distinguishes missing, null, wrong kind, duplicate IDs, dangling
endpoints and duplicate ordered pairs. Self-edges and cycles are valid data.
Adjacency preserves original edge order; finite head-index BFS returns the complete
reachable component or throws, with no partial successful result.

Construction uses the original Navigation ledger. Later catalogue, source and BFS
queries are explicit independent full-source operations. Logical retained-byte
quotas do not cap process RSS or caller computation. Public API promotion, merge
and release require a separate owner decision. Controlled timing remains HOLD.

The released successor (available since 1.7.0) exposes the checked API
described in <doc:SourceBoundGraphs>; storage and reducers remain non-public.
This historical experiment does not override the current public guide.
