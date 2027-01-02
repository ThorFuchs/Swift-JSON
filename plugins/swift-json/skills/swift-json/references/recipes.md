# Public-API recipes for exact-version qualification

Use the relevant function in the [canonical executable source](../assets/consumer/Sources/Consumer/Consumer.swift).
The Swift assets are the sources of the compiled consumers;
there are no separately maintained Markdown Swift fences. The all-fifteen
[manifest](../assets/consumer/Package.swift) is for acceptance, not minimal use.
The compatibility map lists declaration/DocC hashes and recipe marker IDs.

"Since" names the release that introduced the capability. The code itself compiles on
2.x; for a 1.x consumer translate the names with [migration](migration.md).

| Marker / function | Since | Minimal direct imports | Behavior asserted |
| --- | --- | --- | --- |
| exact-presence / exactPresence | 1.6 | JSON | >2^53 parse, checked UInt64 read/report, strict write/roundtrip, absent/null, exact scalar keys, duplicate rejection |
| native-numbers / nativeNumbers | 1.6; spelling 2.0 | JSON | Integer projection, exact decimal 0.1 rejection, explicit finite rounding, Double to exact decimal |
| schema / schemaEvaluation | 1.6 | JSON, JSONSchema | Offline compile, valid/invalid, finite exhausted evaluation error, incomplete diagnostics with completed verdict, packaged registry |
| examples / certifiedExamples | 1.6 | JSON, JSONSchema, JSONSchemaExamples | Fixed seed/profile, repeatable trace/value, attached and independent native verdict |
| streaming / chunkedNDJSON | 1.6 | JSON, JSONStreaming | One-byte chunks split UTF-8/tokens, CRLF, final no-newline record, terminal EOF, truncated record, terminal error and lifetime record quota |
| navigation / navigationCoverage | 1.6 | JSON, JSONInspection | Physical/virtual roots, complete/restricted/stopped coverage, cumulative work refusal |
| patch / stagedPatch | 1.6 | JSON, JSONPatch | Success, failed later test, caller unchanged, removal distinct from null, Merge Patch |
| html / inertHTML | 1.6 | JSON, JSONRendering | Hostile-looking key/value escaped as inert data; no browser execution |
| located-stream / locatedRootArray | 1.8 | JSON, JSONStreaming | Exact UTF-8 byte spans with leading whitespace and multi-byte text, completion event, provisional yields before a truncated-array failure |
| shape-snapshot / shapeAndSnapshot | 1.7 | JSON, JSONInspection | Observed column kinds, explicit null versus missing, complete versus prefix coverage, snapshot records and values |
| batch / orderedBatch | 1.9 | JSON, JSONInspection | Ordered repeats, exact >2^53, null as value, `optionalValues` nil only for missing, wrong-kind and missing errors, request cap |
| store / configuredStore | 1.9 | JSON, JSONInspection | Integer IDs by exact value, no kind conversion, scalar-distinct string IDs, complete follow, batch read, follow capacity error, owner-bound positions, dangling link refusal |
| transform / boundedTransform | 1.7, 1.9 | JSON, JSONTransform | Pull-to-EOF exact output with preserved numbers, terminal result limit, `selectIndices`, `incompleteSelection` |
| dsl / authoredDSL | 2.0 | JSON, JSONSchema, JSONValueDSL, JSONSchemaDSL | Authored exact value with distinct scalar keys, typed schema components valid/invalid, offline missing-reference compile failure |
| canonical-json / canonicalJSON | 1.10 | JSON | Deterministic UTF-16 key order, preserving rejection, explicit rounding |
| versioned-envelope / versionedEnvelope | 1.10 | JSON | Pinned payload digest, Int64 boundary roundtrip, invalid version and corrupted payload refusal |
| structural-difference / structuralDifference | 1.10 | JSON, JSONPatch | Exact equality, deterministic operations and application to target, finite operation refusal |
| visual-difference / visualDifference | 1.10 | JSON, JSONRendering | Escaping, static CSP, text markers, native patch download |
| text-sequence / textSequence | 1.10 | JSON, JSONStreaming | RS/LF writer roundtrip, scalar truncation, counted recovery and cumulative quota failure |
| jsonpath / boundedJSONPath | 1.11 | JSON, JSONPath | Ordered exact values, typed and normalized paths, duplicates, syntax refusal and evaluation budget failure |
| detailed-diagnostics / detailedDiagnostics | 1.11 | JSON, JSONSchema | Invalid verdict, Basic parity, exact output bytes, independent materialization refusal and reuse |
| number-spelling / numberSpelling | 2.0 | JSON | Plain decimal output, preserved lexemes, equality independent of spelling, floating-point identity, negative zero, output budget failure |
| codec-statistics / codecStatistics | 2.0 | Foundation (Data only), JSON | One method with `statistics:`, source custody and map, writer accounting, statistics unchanged on failure |
| plan-statistics / planStatistics | 2.0 | JSON, JSONSchema, JSONPath, JSONPatch | Raw compile, Basic/Detailed parity, ordered repeats, removed versus present null |
| typed-location-diagnostic / typedLocationDiagnostic | 1.12 | Foundation (Data only), JSON, JSONInspection | Relative selection, root-bound Pointer recovery, source coherence, typed adapter and location opt-in |
| complete-collections / completeCollections | 1.12 | JSON, JSONStreaming, JSONTransform | Strict completion, inclusive count, truncation refusal, Transform order |
| rendering-presets / renderingPresets | 1.12 | JSON, JSONRendering | Script-free syntax and interactive/default parity |
| numeric-error-location / numericErrorLocation | 1.12.1 | JSON | Token-start UTF-8 byte offset, opt-in location, unchanged standalone and resource error identity |
| separated-scalar-eof / separatedScalarEOF | 1.12.1 | JSON, JSONStreaming | Final number, whitespace tail, malformed and truncated final token, terminal failure |
| numeric-budget-tuning / numericBudgetTuning | 1.12.1 | JSON | Explicit two-ceiling tuning, unchanged other caps and accounting, N/N-1 boundary |
| sha256 / sha256Digests | 1.13 | JSON | Published vector, incremental parity, equal digests for canonically equal values |
| preview-model / previewModel | 1.13 | JSON, JSONRendering | Preorder classification, color and inline text, same options as the renderer |
| jsonc-input / jsoncInput | 2.0 | JSON | Strict default refusal, opt-in comments and trailing commas, unterminated comment |
| value-access / valueAccess | 2.0 | JSON | Literals, key/index/pointer subscripts, null versus missing, exact `intValue`, rounding `doubleValue`, number order |
| foundation-coding / foundationCoding | 2.0 | Foundation, JSON | `JSON.Decoder`/`JSON.Encoder` strategies, Decimal, ISO dates with milliseconds, exact integers, DecodingError |
| direct-model / directModel | 2.0 | JSON | Hand-written JSONDecodable/JSONEncodable, ignored and rejected unknown members, missing field |
| typed-cancellation / typedCancellation | 2.0 | JSON | Open failure codes with `default`, cancellation as JSONFailure, `do throws(JSONFailure)` in a closure |
| byte-streams / byteStreams | 2.0 | JSON, JSONStreaming | Any byte collection as input, append to a buffer, chunked source decoded into models, chunked output |
| foundation-graph / foundationGraph | 2.0 | Foundation, JSON, JSONBridges | `Any` graph to exact value and back |
| guided-generation / guidedGeneration | 2.0 | JSON, JSONFoundationModels | Portable schema profile check: admitted and refused; the framework half is not executed |
| computed-changes / computedChanges | 2.1 | JSON, JSONPatch | Records matched by key become a move, merge patch difference, refusal of null |
| i-json / interoperableJSON | 2.1 | JSON | RFC 7493 profile accepts binary64 values, refuses lossy numbers and noncharacters |
| command-library / commandLibrary | 2.1 | JSON, JSONCommands | JSONPath matches in-process, invalidity as exit 1 without failure, compile failure as exit 3 |
| schema-inference / schemaInference | 2.2 | JSON, JSONSchema | Required and closed members, every sample valid, other data refused |
| swift-types / swiftTypes | 2.2 | JSON, JSONSchema, JSONCodeGen | Swift struct with optional member and CodingKeys from samples |
| provider-schema / providerSchema | 2.2 | JSON, JSONSchema | Tool fragment, local compatibility issues, refusal instead of a changed schema |
| earlier-drafts / earlierDrafts | 2.2 | JSON, JSONSchema | Draft 7 refused by default, explicit compatibility evaluates `dependencies` |

## Macros

The [macro source](../assets/macros-consumer/Sources/MacrosConsumer/MacrosConsumer.swift) and
its [manifest](../assets/macros-consumer/Package.swift) use the separate package
Swift-JSON-Macros 2.1.0. It downloads and compiles swift-syntax.

| Marker / function | Since (Macros) | Minimal direct imports | Behavior asserted |
| --- | --- | --- | --- |
| macro-model / macroModel | 2.0 | JSONMacros | `@JSONCodable` with `@JSONName` and an exact number, nil left out, rejected unknown and missing members |
| macro-literals / macroLiterals | 2.0 | JSONMacros, JSONPathMacros | `#json`, JSONC literal and `#jsonPath`, checked while compiling |
| macro-schema / macroSchema | 2.1 | JSONMacros, JSONSchemaMacros | `@JSONSchema` with constraint and description, written value valid, broken value invalid |

A property needs an explicit type unless its initial value is a plain literal. When a
client coded by Swift's synthesized `Codable` moves over, its member names stay the same.

## Run them

Copy an asset consumer into a fresh directory outside a library checkout before
running it. It resolves public HTTPS exact versions and writes Package.resolved and the
cache/config/security/scratch outputs chosen by the caller. Compile and run both
configurations to verify its assertions. Failed checks throw and exit nonzero,
including in Release; a printed success string is not the acceptance predicate.
No library sources, schemas or private meters are copied into this package.
