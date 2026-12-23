# ``JSON``

Exact values and strict, bounded UTF-8 coding with Swift 6.4+.

The package declares macOS 15, iOS 18, tvOS 18, watchOS 11 and visionOS 2 deployment minimums. Native
development uses macOS/SDK 27+; Linux and WASI have separate qualification scopes.

``JSONNumber`` stores a sign, decimal digits and a bounded decimal exponent.
Equivalent decimal spellings compare mathematically; integers beyond binary64
precision remain distinct. ``JSONKey`` and string values compare decoded Unicode
scalars without canonical normalization. ``JSONObject`` preserves insertion order
and uses order-independent equality. A duplicate decoded key is a syntax error.

``JSONParser`` and ``JSONWriter`` share the incremental strict codec used by
JSONStreaming. Parsing requires one complete root, trailing whitespace and EOF.
Configuration files written as JSONC (JSON with comments, as in VS Code settings or
`tsconfig.json`) parse with `JSONParsingOptions(syntax: .jsonc)`: `//` and `/* */`
comments count as whitespace and one trailing comma may close an array or object.
``JSONSyntax`` is opt-in; strict RFC 8259 stays the default everywhere.
``JSONInteroperability`` goes the other way: ``JSONInteroperability/iJSON`` refuses
numbers and text that other software may misread. See <doc:NumericFidelity>.
The writer supports compact/pretty output, insertion/scalar key order and
preserved/normalized decimal spelling. Scalar sorting is deterministic JSON
output, not a cryptographic canonicalization standard. For that, use
``JSONCanonicalWriter``, which writes RFC 8785 (JCS) canonical bytes: UTF-16 key
order, short string escapes and ECMAScript binary64 numbers. By default it refuses
a number whose binary64 spelling would change its exact value. ``JSONEnvelope``
builds on it: a typed, versioned payload in canonical bytes with a SHA-256
digest that decoding verifies. See <doc:VersionedEnvelopes>.

``JSONValueEncoder`` and ``JSONValueDecoder`` implement native value-based
Codable. Direct JSON/JSONObject round-trips preserve raw scalar keys and numbers.
String dictionaries fail explicitly if canonical String equality would collapse
keys; CodingKey enumeration rejects changed scalar spellings. User callback errors
propagate. Integer conversion is exact; native Float/Double projections round to
the requested finite binary type. Use the exact JSONNumber conversion to prove
mathematical equality. Standalone number conversion provides exact or rounded policies. Binary floating bridges admit at most 822 bytes
using 800 significant digits plus a sticky tail, preserving binary32/binary64
rounding boundaries without opaque whole-token scans. Data/date behavior is configured through
``JSONCodingOptions``. The library does not use Foundation JSON serialization. Base64 uses metered
native loops. The explicit ISO-8601 strategy renders UTC with fractional seconds, encodes
four-digit years 0000–9999 and caps input at 128 UTF-8 bytes. External Codable
bridges inherit the external coder's key/numeric fidelity.

``JSONPointer`` implements RFC 6901, including percent-decoded URI fragments and
strict runtime array indices. ``JSONPresence`` distinguishes missing, null and a
present non-null value. Construction helpers enforce limits before insertion.
``JSONDocument`` owns its input and bounded source mapping;
``JSONPreview`` caps traversal and redacts exact keys before accessing their
payloads. Previews are diagnostic snippets and may be incomplete JSON.

## Resource and ownership policy

Every default ``JSONLimits`` profile is finite. Per-value capacities and
cumulative work quotas are inclusive; overflow and exhaustion produce a
structured ``JSONFailure``. Cancellation is checked at entry, before growth and
within bounded work intervals. Caller Codable callbacks remain caller work.

The input-byte ceiling is not a promised admitted document size. Number-heavy
inputs may reach the independent `numericWorkUnits` quota first, and that work
also counts against `workUnits`. For trusted larger chart data, explicitly set
only those two ceilings on a copy of the balanced ``JSONLimits`` profile (for
example to the existing offline values). All other capacities still apply; never
automatically escalate budgets on untrusted input. Inspect the resource metric
on ``JSONFailure`` or successful report statistics.

``JSONOperationReport`` exposes charged counts and peak logical retention.
Accounting version 1 uses published logical weights, not heap size, allocation
count, elapsed time or RSS. Metrics checked only as capacity predicates have no
cumulative charge and report zero. Reports are Sendable when their result is.
Immutable values/configurations are checked Sendable; mutable operation state
belongs exclusively to each invocation.

## Topics

### Developer tasks

- <doc:DeveloperTasks>
- <doc:LocationInterop>

### Guides

- <doc:ExactValuesAndCoding>
- <doc:DirectModelCoding>
- <doc:QuickEntryPoints>
- <doc:NumericFidelity>
- <doc:CommandLine>
- <doc:ExactPersistence>
- <doc:VersionedEnvelopes>
- <doc:Composition>

### Exact model
- ``JSON/JSON``
- ``JSONNumber``
- ``JSONKey``
- ``JSONObject``
- ``JSONMember``
- ``JSONComparison``

### Codec and native coding
- ``JSONParser``
- ``JSONSyntax``
- ``JSONInteroperability``
- ``JSONWriter``
- ``JSONWritingOptions``
- ``JSONCanonicalWriter``
- ``JSONEnvelope``
- ``JSONEnvelopeOptions``
- ``JSONEnvelopeEncoding``
- ``JSONEnvelopeFailure``
- ``JSONIndentationUnit``
- ``JSONValueEncoder``
- ``JSONValueDecoder``
- ``JSONCodingOptions``
- ``JSON/JSON/Decoder``
- ``JSON/JSON/Encoder``

### Direct model coding
- ``JSONDecodable``
- ``JSONEncodable``
- ``JSONReader``
- ``JSONEmitter``
- ``JSONFieldTable``
- ``JSONObjectState``

### Navigation and diagnostics
- ``JSONPointer``
- ``JSONPresence``
- ``JSONDocument``
- ``JSONPreview``
- ``JSONDiagnostic``
- ``JSONStructuredDiagnostic``
- ``JSONFailure``

### Resource policy
- ``JSONCompositionScope``
- ``JSONLimits``
- ``JSONResourceMetric``
- ``JSONOperationStatistics``
- ``JSONOperationReport``

### Scoped reads

- <doc:ScopedReads>
- ``JSONReadCursor``
- ``JSONAccessFailure``
