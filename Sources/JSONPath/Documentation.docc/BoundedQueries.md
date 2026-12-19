# Bounded queries

Compile a query once and evaluate it against exact immutable JSON values.

The 1.11 development API keeps the compiled plan opaque and `Sendable`.
Compilation and evaluation each have an independent finite policy, with one
cumulative ledger within each invocation. Reusing the plan does not reuse
mutable execution state or waive evaluation-time admission.

```swift
import JSON
import JSONPath

let queryRoot = try JSONParser().parse(#"{"items":[{"n":12},{"n":8},{"n":15}]}"#)
let queryPlan = try JSONPathCompiler().compile("$.items[?@.n >= 10].n")
let queryReport = try JSONOperationReport.collecting { statistics in try JSONPathEvaluator().evaluate(queryRoot, using: queryPlan, statistics: &statistics) }
precondition(queryReport.result.map(\.normalizedPath) == ["$['items'][0]['n']", "$['items'][2]['n']"])
```

A successful result is a complete ordered list of occurrences. Repeated
selectors retain duplicates. Arrays use ascending child order unless a
selector specifies another order; objects use insertion order, an
implementation choice where RFC 9535 leaves object ordering unspecified.
A present JSON null is a value; an absent selection produces no occurrence.
The typed location and normalized path identify a node relative to this root,
not a global identity or a mutable handle. Values alias immutable input payloads.

Use the report methods for charged compilation/evaluation statistics. In
evaluation, `outputBytes` counts the emitted normalized-path UTF-8 bytes,
not a JSON serialization. Logical retained bytes are not RSS or native stack
measurement. Deep copied paths and repeated selectors can be expensive;
finite work and live retention ceilings refuse instead of returning partial
results. The current development grammar ceiling is 32 combined filter,
grouping and function scopes. Caller limits may be lower. Grammar compilation
uses explicit invocation-owned continuations instead of recursive grammar
calls. Each continuation reserves 128 logical retained bytes while live;
its processing charges compile work. Plan payload accounting is separate.
The recovery changes compilation work/peak-retention reports and may refuse
formerly tight compilation budgets; it does not change the grammar ceiling,
compiled plan representation or evaluation accounting.

Malformed or ill-typed queries throw ``JSONPathCompilationFailure``. A
nesting-policy refusal is distinct from malformed syntax. Resource and
configuration failures remain `JSONFailure`; cancellation remains
`JSONFailure.cancelled`. No failed invocation publishes a successful report.
The five standard functions use exact value semantics; I-Regexp uses the
pinned Unicode 13.0.0 scalar tables. Invalid regex syntax or non-string
regex arguments yield logical false, not a resource refusal. The full
supported-host platform and safety gates are required before release.
