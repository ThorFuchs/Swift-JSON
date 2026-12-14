# Swift-JSON

[![Release 1.12.1](https://img.shields.io/badge/release-1.12.1-2ea44f)](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1)
[![Swift 6.4+](https://img.shields.io/badge/Swift-6.4%2B-F05138?logo=swift&logoColor=white)](#requirements-and-products)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)
[![Native CI](https://github.com/ThorFuchs/Swift-JSON/actions/workflows/native.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-JSON/actions/workflows/native.yml)
[![Linux CI](https://github.com/ThorFuchs/Swift-JSON/actions/workflows/linux.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-JSON/actions/workflows/linux.yml)
[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-555?logo=apple&logoColor=white)](#requirements-and-products)
[![iOS 18+](https://img.shields.io/badge/iOS%20%2F%20iPadOS-18%2B-555?logo=apple&logoColor=white)](#requirements-and-products)
[![Linux](https://img.shields.io/badge/Linux-arm64%20%7C%20x86__64-555?logo=linux&logoColor=white)](Documentation/Architecture/Linux.md)
[![WASI](https://img.shields.io/badge/WASI-wasm32-654FF0?logo=webassembly&logoColor=white)](Documentation/Architecture/WebAssembly.md)

**Exact JSON for modern Swift — from strict input to validated, transformed and canonical output.**

Swift-JSON gives applications one consistent JSON model. It keeps decimal values
exact, preserves Unicode scalar identity, and makes resource limits and
cancellation part of the operation contract. Published 1.12.1 has thirteen libraries
and a CLI, no external root-package dependencies, task-oriented guides and
additive API conveniences released in 1.12.0. Patch 1.12.1 preserves that public
API graph and resource policy while hardening numeric diagnostics and streaming EOF.

[Developer guide](Documentation/DeveloperGuide/README.md) · [Documentation](https://thorfuchs.github.io/Swift-JSON/) · [Quick start](#installation) · [Latest release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1) · [Developer kit](Documentation/AgentDeveloperKit.md)

## What's new in 1.12.1 — Consumer integration and diagnostic hardening

Released **12 December 2026**. Document numeric failures now report token-start
UTF-8 offsets; standalone number errors stay unlocated. Whitespace-separated
streams validate pending final scalars at EOF. Numeric calibration and explicit
finite work-quota tuning guidance ship without changing defaults or weights.
See the [published release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1),
[release notes](Documentation/ReleaseNotes/1.12.1.md) and
[publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.1Publication.md).

## What's new in 1.12.0 — Developer Experience & API consolidation

Released **11 December 2026**. Twenty-four runnable developer tasks, eleven
additive report/plan conveniences, typed locations and structured diagnostics,
complete collectors, rendering presets and a distinct RFC 9535 `jsonpath` CLI.
See the [release notes](Documentation/ReleaseNotes/1.12.0.md),
[typed locations and diagnostics](Documentation/DeveloperGuide/LocationsAndDiagnostics.md)
and [complete operations](Documentation/DeveloperGuide/CompleteOperations.md).

## What's new in 1.11.0 — Queries and Diagnostics

Released **10 December 2026**. This release adds a fourteenth public product (thirteen libraries
and the CLI), with zero external root dependencies. JSONPath is separate from
JSON Pointer and JSONTransform; its immutable compiler/evaluator preserves exact
occurrences and bounded resource semantics. Detailed schema diagnostics are
opt-in through the existing validator; they retain actual application and
reference coordinates and separately bounded output without changing Flag/Basic.

See the [release notes](Documentation/ReleaseNotes/1.11.0.md),
[qualification checklist](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.11.md),
[bounded JSONPath guide](Sources/JSONPath/Documentation.docc/BoundedQueries.md)
and [schema diagnostics guide](Sources/JSONSchema/Documentation.docc/JSONSchema.md).
See the [publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.11Publication.md) and
[versioned assets](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.11.0).

## What's new in 1.10.0 — Exact Interchange

Released **26 November 2026**. Five additions make exact interchange easier:

| Feature | What it enables |
| --- | --- |
| Canonical JSON (RFC 8785) | Deterministic JCS bytes for hashing and signing; explicit preserving vs rounding policy |
| Versioned envelopes | Canonical records with SHA-256 payload integrity and portable Int64 schema versions |
| Structural differences | Deterministic RFC 6902 patches that transform the source into the target; not necessarily minimal |
| Visual differences | Script-free HTML comparison with accessible change markers and patch downloads |
| JSON text sequences (RFC 7464) | Bounded reading and writing, explicit truncation detection and opt-in malformed-text recovery |

See the [release notes](Documentation/ReleaseNotes/1.10.0.md) and [publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.10Publication.md).
The tag is pinned to [`564ca8ce5ea057edc847666c4223da20084fc59c`](https://github.com/ThorFuchs/Swift-JSON/commit/564ca8ce5ea057edc847666c4223da20084fc59c).
The [release assets](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.10.0) include the exact source archive, thirteen compiled
DocC catalogs, checksums and the [qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.10.0/Swift-JSON-1.10.0-qualification.json).
All 21 hosted checks passed; controlled performance was explicitly excepted,
not measured. Platform badges describe the supported deployment/qualification
scope, not runtime testing on every OS version or WASI host.

Earlier releases added [bounded structural workflows](#bounded-structural-workflows-available-since-190)
and indexed selection (1.9.0), located root-array streaming (1.8.0), and
source-attached Inspection, Transform and optional DSLs (1.7.0).

Maintained by [Thorsten Fuchs](https://github.com/ThorFuchs). Swift-JSON follows
semantic versioning. Retain `Package.resolved` for reproducible builds; `main`
tracks development.

[1.6.1](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.6.1) remains a separate
maintenance release with eight libraries plus CLI and its own eight-catalog
documentation. Inspection, Transform and the authored DSLs require 1.7.0 or later.
Historical qualification records retain their original source and platform scopes;
see the [maintenance notes](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.6.1.md).

## Why Swift-JSON?

JSON is simple on the wire, but its meaning can become less precise as it moves
through an application. A large integer may be rounded by a binary floating-point
bridge. Swift String equality may merge keys with different scalar spellings.
Schema failure may be confused with an exhausted evaluator. A stream may yield a
value before the enclosing document's final bytes have been checked.

Swift-JSON keeps those boundaries explicit:

- **Exact decimal meaning.** `9007199254740993` remains distinct from
  `9007199254740992`. Equivalent decimal spellings compare mathematically.
- **Faithful text and keys.** Strings and keys compare decoded Unicode scalars,
  without canonical normalization. Objects preserve insertion order while equality
  ignores member order.
- **One strict codec.** Complete documents and streams use the same UTF-8 grammar.
  Malformed input, duplicate decoded keys and trailing data produce errors.
- **Offline schema plans.** Compile Draft 2020-12 schemas and explicitly supplied
  resources once, then share immutable plans across independent validations.
- **Finite, observable work.** Every default profile is finite. Bounded operations
  enforce cumulative quotas and offer public reports of charged work and logical
  retention.
- **Clear completion.** Patch results are staged; stream completion certifies the
  framing boundary; awaited sinks make acceptance and backpressure explicit.

The package fits data processing, configuration, schema-driven tooling and
applications handling untrusted JSON. Its native Codable layer also provides a
familiar route from Swift models to the exact value model.

## Requirements and products

| Requirement | Supported baseline |
| --- | --- |
| Swift tools and compiler | 6.4 or later |
| Swift language mode | 6 |
| Deployment target | macOS 15, iOS 18 or iPadOS 18 and later; Linux; WASI |
| Development SDK | macOS/SDK 27 (Xcode 27) for Swift 6.4 |
| Runtime dependencies | None outside the package and platform SDK |
| License | Apache-2.0 original code, with retained upstream notices |

Choose the products your application needs:

| Product | Use it for |
| --- | --- |
| **JSON** | Exact values, strict parsing/writing, native Codable, Pointer, presence, checked construction, source documents and diagnostics |
| **JSONSchema** | Draft 2020-12 compilation/evaluation, offline registries, bounded regex, annotations, raw declaration inspection and opt-in Detailed diagnostics since 1.11.0 |
| **JSONSchemaExamples** | Opt-in deterministic exact candidates, conservative typed construction and native schema certification, introduced in 1.6.0 |
| **JSONStreaming** | Pull syntax events and values, strict NDJSON, RFC 7464 text sequences, root-array elements and awaited output chunks |
| **JSONHTML** | Exact HTML and immutable exports; structured forms/cards and bounded previews in 1.6.0 |
| **swift-json** | Bounded command-line JSON workflows (available since 1.5.0) |
| **JSONBridges** | Opt-in native integer, Double and Foundation Decimal conversions (available in the 1.4.0 tag and 1.5.0 release) |
| **JSONNavigation** | Opt-in exact many-node DFS, physical/virtual scopes, finite metadata and explicit coverage, introduced in 1.6.0 |
| **JSONPath** | Since 1.11.0: immutable bounded RFC 9535 queries and ordered exact matches; see [bounded queries](Sources/JSONPath/Documentation.docc/BoundedQueries.md) |
| **JSONInspection** | Array evidence, source-attached snapshots, selected trees, sparse object-row tables, exact sets/numeric matrices and directed graphs with bounded BFS |
| **JSONTransform** | Exact compiled query plans, guarded pull execution and finite cumulative limits; see the [public guide](Sources/JSONTransform/Documentation.docc/ScopedTransforms.md) |
| **JSONValueDSL** | Trusted authored exact objects and arrays; finite checked finalization |
| **JSONSchemaDSL** | Trusted authored Draft 2020-12 documents using the native compiler/validator |
| **JSONPatch** | Staged RFC 6902 JSON Patch and RFC 7396 Merge Patch |

`JSONSchema`, `JSONStreaming`, `JSONPatch`, `JSONHTML` and opt-in `JSONBridges` build on `JSON`. The package-private
`JSONRegexRuntime` is an implementation detail and has no public product. The root
SwiftPM dependency graph is empty. Qualification and benchmark tools are separate
packages. The opt-in JSONInspection product depends only on JSON and
JSONNavigation; core never re-exports it. JSONPath depends on JSON and the same
private JSONRegexRuntime used by JSONSchema; core does not re-export JSONPath.

The optional `JSONSchemaExamples` product depends only on JSON and
JSONSchema. It prepares immutable offline resources and offers exact declared hints
and conservative typed candidates. Every returned value has passed native validation
against the original root. The supported subset includes exact numeric/string bounds,
required objects, positional arrays, static references, composition hints, contains
minima and bounded anchored ASCII-pattern proposals. Unsupported or exhausted search
is explicit and does not establish unsatisfiability. See [generate verified examples](#generate-verified-schema-examples)
and the [compiled public guide consumer](Examples/SchemaExamplesConsumer/README.md).

The inherited Linux increment adds portable schema integrity for its qualified products
without runtime dependencies. Its initial qualification scope is Swift 6.4+,
64-bit Ubuntu 24.04/glibc; see the [Linux contract](Documentation/Architecture/Linux.md)
for execution gates and limits.

The separately qualified WASI core scope targets full-language Swift 6.4
`wasm32-unknown-wasip1`, with finite defaults and exact persistence. Its
[platform contract](Documentation/Architecture/WebAssembly.md) documents resource
packaging, execution hosts, qualification scope and safety limitations. Browser
and Embedded Swift hosting require separate qualification. JSONSchemaExamples has native
source-bound G1–G7 and caller-lifetime repair evidence. The released combined-source
qualification is recorded in [G8 integration](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.6/G8Integration.md)
and the [1.6.0 qualification notes](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.6.0.md);
earlier stage receipts retain their original source and unfinished gates.

## Installation

Add the package to your `Package.swift`:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-JSON.git", from: "1.12.1")
```

Then add products to your target dependencies:

```swift
.product(name: "JSON", package: "swift-json"),
.product(name: "JSONSchema", package: "swift-json")
```

Add `JSONStreaming`, `JSONPatch`, `JSONHTML`, `JSONBridges`, `JSONNavigation`,
`JSONSchemaExamples`, `JSONInspection`, `JSONTransform`, `JSONValueDSL` or
`JSONSchemaDSL` in the same way when needed. A local checkout can use
`.package(path: "../Swift-JSON")`. The requirement above accepts compatible 1.x
releases from 1.12.1; use `exact: "1.12.1"` when reproducing this release.
Select `.product(name: "JSONPath", package: "swift-json")` for RFC 9535 queries; see the
[independent JSONPath consumer](Tools/JSONPathQualification).
See the [core consumer](Examples/Consumer) for a complete buildable manifest.
The website tracks `main`; release assets include compiled DocC catalogs for the
exact released source.

## 1.11 — bounded queries and diagnostics

These three examples require 1.11.0 or a compatible later release. They execute in the external
README consumer and are synchronized with the corresponding DocC guides.

### Query exact occurrences with JSONPath

```swift
import JSON
import JSONPath

let queryRoot = try JSONParser().parse(#"{"items":[{"n":12},{"n":8},{"n":15}]}"#)
let queryPlan = try JSONPathCompiler().compile("$.items[?@.n >= 10].n")
let queryReport = try JSONPathEvaluator().evaluateWithReport(queryRoot, using: queryPlan)
precondition(queryReport.result.map(\.normalizedPath) == ["$['items'][0]['n']", "$['items'][2]['n']"])
```

Choose JSONPath for RFC 9535 queries, not for transforming values. Plans are
immutable and reusable; each invocation has its own finite budget. See
[bounded queries](Sources/JSONPath/Documentation.docc/BoundedQueries.md).

### Capture Detailed schema diagnostics

```swift
import JSON
import JSONSchema

let diagnosticSchema = try JSONSchemaCompiler().compileWithReport(
    JSONParser().parse(#"{"properties":{"count":{"type":"number"}}}"#)
).result
let diagnosticReport = try JSONSchemaValidator().validateDetailedWithReport(
    JSONParser().parse(#"{"count":"bad"}"#), against: diagnosticSchema)
let diagnosticOutput = try diagnosticReport.result.outputWithReport()
let diagnosticBytes = try JSONWriter().write(diagnosticOutput.result)
precondition(!diagnosticReport.result.isValid && diagnosticReport.result.diagnosticsComplete)
precondition(diagnosticOutput.result.objectValue?["valid"] == .boolean(false))
precondition(diagnosticOutput.statistics[.outputBytes] == UInt64(diagnosticBytes.count))
```

A completed invalid verdict is distinct from an operational failure. Detailed
capture and output materialization have separate finite limits. The legacy
Flag/Basic API remains unchanged. See [schema diagnostics](Sources/JSONSchema/Documentation.docc/JSONSchema.md).

### Write a constructed integer in ordinary decimal notation

```swift
import JSON

var integerWriting = JSONWritingOptions(numberStyle: .preserved)
integerWriting.writesPlainConstructedIntegers = true
let constructedInteger = JSON.number(JSONNumber(integer: 60_000))
let plainText = try JSONWriter(options: integerWriting).writeString(constructedInteger)
precondition(plainText == "60000")
```

The opt-in affects only constructed integral values of at most 21 digits in
preserved-number mode. Parsed lexemes and normalized/canonical output retain
their existing semantics. See [exact values](Sources/JSON/Documentation.docc/ExactValuesAndCoding.md).

## Quick entry points and native bridges (available in the 1.4.0 tag and 1.5.0 release)

The released ergonomic entry points provide a shallow discovery hub. Existing parser/writer and
report APIs remain the semantic authorities; no migration is required.

```swift
let quick = try JSON.parse(#"{"n":9007199254740993,"note":null}"#)
let quickCount = try quick.read { try $0["n"].requiredInteger(as: UInt64.self) }
precondition(quickCount == 9_007_199_254_740_993)
let quickDecimal = try JSON.number(parsing: "0.1")
precondition(quickDecimal.numberValue != nil)
```

Add the optional `JSONBridges` product dependency and import it explicitly:

```swift
import JSONBridges

let bridgeCount: UInt64 = 9_007_199_254_740_993
let bridgeNumber = bridgeCount.jsonNumber() // Trusted, unmetered integer construction.
let bridgeRecovered = try UInt64(jsonNumber: bridgeNumber)
precondition(bridgeRecovered == bridgeCount)
let bridgeTenth = try JSONNumber(parsing: "0.1")
let bridgeRounded = try Double(jsonNumber: bridgeTenth, policy: .rounded)
precondition(bridgeRounded == 0.1)
```

Exact Double projection rejects decimal 0.1. A finite Double's round-trip decimal
text is distinct from its exact binary rational. Read the
[entry-point guide](Sources/JSON/Documentation.docc/QuickEntryPoints.md),
[numeric fidelity guide](Sources/JSONBridges/Documentation.docc/NumericFidelity.md)
and [before/after crosswalk](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Ergonomics/README.md).

## Typed authored DSLs (available since 1.7.0)

Select the optional `JSONValueDSL` and `JSONSchemaDSL` products explicitly. They add
syntax over the same exact model and schema engine; neither is imported by core.
Both products are available in the 1.7.0 release.

```swift
import JSONValueDSL
import JSONSchemaDSL

let authoredTenth = try JSONNumber(parsing: "0.1")
let authoredJSON = try JSONValueDSL.object {
    Field("amount", exactNumber: authoredTenth)
    Field.array("nested") { Element.array { Element(1); Element(2) } }
}
let authoredSchema = try JSONSchemaDSL.document {
    Schema.type(.object)
    Schema.properties {
        Property("amount") { Schema.type(.number); Schema.minimum(authoredTenth) }
    }
    Schema.required("amount")
}
let authoredPlan = try JSONSchemaCompiler().compile(authoredSchema)
let authoredResult = try JSONSchemaValidator().validate(authoredJSON, against: authoredPlan)
precondition(authoredResult.isValid)
```

This syntax is for **trusted authored configuration**. Callbacks, wrapper collection
and staging are unmetered. Only iterative finalization and schema-document admission
share a finite ledger; there is no staging/RSS bound or whole-DSL cumulative report.
Use checked accumulators or the parser for dynamic untrusted input. Exact duplicates
throw, scalar-distinct keys remain distinct, omitted branches emit nothing, and arrays
expand only through explicit `Elements(contentsOf:)`. There is no implicit Float/Double
bridge, requiredness inference, default application or custom schema validator.

See the [value guide](Sources/JSONValueDSL/Documentation.docc/AuthoredValues.md),
[schema guide](Sources/JSONSchemaDSL/Documentation.docc/AuthoredSchemas.md),
[public-only consumer](Examples/DualDSL) and [qualification scope](https://github.com/ThorFuchs/Swift-JSON/tree/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/DualDSL).
The shared JSONDSLCore module has no standalone product; its typed composition contracts
support the two optional APIs. Typed schema synonyms and an umbrella import remain deferred.

## Parse, inspect and write exact values

```swift
import JSON

let parser = JSONParser()
let value = try parser.parse(#"{"count":9007199254740993,"note":null}"#)
let count = try JSONPointer(parsing: "/count").resolve(in: value)
let exact = try count.numberValue!.integer(as: Int64.self)
precondition(exact == 9_007_199_254_740_993)

let encoded = try JSONWriter().write(value)
let roundTrip = try parser.parse(encoded)
precondition(roundTrip == value)
```

The optional accessors inspect the value kind without coercion. This example unwraps
a number from known input; applications should handle a missing or mismatched kind.
`requiredMember` requires presence, while `JSONPresence` distinguishes absence from
explicit null:

```swift
let note = try value.presence(of: "note")
let missing = try value.presence(of: "missing")
precondition(note == .null)
precondition(missing == .absent)
```

Scalar identity also survives object construction:

```swift
let keys = try JSONObject(members: [
    JSONMember("\u{e9}", value: 1),
    JSONMember("e\u{301}", value: 2)
])
precondition(keys.count == 2)
```

`JSONNumber` supports bounded exact integer, Double and Decimal conversion. Exact
Double conversion rejects decimal `0.1`; choose `.rounded` explicitly when finite
rounding is appropriate. Preserved writing uses original numeric lexemes when
available. Scalar key sorting is deterministic output, without a cryptographic
canonicalization claim. See [numbers and Unicode](Documentation/Architecture/NumbersAndUnicode.md).

## Use native Codable

```swift
struct Reading: Codable, Equatable {
    let count: UInt64
    let label: String
}

let reading = Reading(count: 9_007_199_254_740_993, label: "sensor")
let bytes = try JSONWriter().encode(reading)
let decoded = try JSONParser().decode(Reading.self, from: bytes)
precondition(decoded == reading)
```

`JSONValueEncoder` and `JSONValueDecoder` work directly with JSON values.
The byte conveniences compose parsing/coding or coding/writing under one cumulative
meter, using the intersection of their configured limits. Direct JSON, JSONObject
and JSONNumber coding preserves exact payloads. String dictionaries fail when Swift
key equality would collapse scalar-distinct JSON keys.

Integer projections are exact; native Float and Double decoding performs finite
rounding. Data uses strict metered Base64 by default. Date uses its Codable behavior
by default; explicit ISO-8601 uses bounded UTC text with fractional seconds and
four-digit years. Foreign Codable encoders/decoders determine their own numeric and
key fidelity. Caller callbacks remain caller-owned work.

## Scoped reads and exact persistence

Release 1.1.0 includes scoped reads, native value-coding conveniences,
exact Version 1 persistence and a measured private wide-object index.
iPadOS acceptance uses the SDK and iPad simulator, including disk persistence;
physical iPad qualification is deferred and nonblocking. Physical iPhone checks
remain required. Simulator results make no physical-device performance claim.
See the [release plan](Documentation/Architecture/Release1.1/Plan.md) and
[qualification policy](Documentation/Architecture/Release1.1/QualificationPolicy.json).

```swift
let scoped = try value.readWithReport { root in
    let exactCount = try root["count"].requiredInteger(as: UInt64.self)
    let optionalNote = try root.stringPresence(of: "note")
    return (exactCount, optionalNote)
}
precondition(scoped.result.0 == 9_007_199_254_740_993)
precondition(scoped.result.1 == .null)
precondition(scoped.statistics[.workUnits] > 0)
```

Throwing String/JSONKey/Int brackets preserve literal scalar keys and typed array
indices. Required access never coerces or defaults. Presence distinguishes absent,
null and a non-null value; native model projection shares the scope's cumulative
meter. Double/Decimal getters require an explicit exact or rounded policy.
Escaped cursors invalidate at scope exit and retain no selected root/source.

```swift
import Foundation

let payload = try JSONCodablePayload(preserving: value)
let transported = try PropertyListEncoder().encode(payload)
let restored = try PropertyListDecoder().decode(JSONCodablePayload.self, from: transported)
let restoredValue = try restored.value()
precondition(restoredValue == value)
```

The explicit wrapper transports a fixed ASCII envelope with strict Base64 of
complete JSON, preserving exact decimals, scalar sequences, order and admitted
number lexemes. It retains validated bytes only. Automatic coding uses finite
balanced limits; explicit limits can tighten them. Foreign coder work remains
caller work. For SwiftData, use `@Attribute(.codable)` in your application target;
see the [executed disk example](Tools/MobileQualification/README.md).

## Compile and validate schemas offline

```swift
import JSONSchema

let schema = try JSONSchemaDocument(parser.parse(
    #"{"type":"object","properties":{"count":{"type":"integer"}},"required":["count"]}"#
))
let plan = try JSONSchemaCompiler().compile(schema)
let result = try JSONSchemaValidator().validate(value, against: plan)
precondition(result.isValid)

let output = try result.output()
precondition(output.objectValue?["valid"] == true)
```

A `false` verdict means a completed validation found an invalid instance. Malformed
schemas, unresolved resources, nonproductive reference cycles, quota exhaustion and
cancellation are operational errors and throw. They propagate through schema branches.

Supply external resources through `JSONSchemaRegistry`; compilation and validation
perform no online resolution. Packaged official meta-schemas retain their pins and
integrity checks. Plans are immutable and Sendable; evaluations own separate state.
A schema containing only `$defs` does not select an instance schema: explicitly root
validation with a `$ref` to the intended definition.

Format is annotation by default. A required format-assertion vocabulary or explicit
`formatAssertion` enables the documented native recognizers. Content keywords remain
metadata. Flag/basic output reflects the diagnostics actually collected; a flag-only
result cannot be upgraded to invent basic errors. Raw declaration inspection exposes
exact constraints and metadata without inferring effective schemas or applying defaults.

The private regex VM uses ECMA-262 2020, fixed Unicode 13.0.0, case-sensitive
u-equivalent behavior and unanchored searches. Compilation, candidate scanning,
states, captures, matching work and cancellation are budgeted. Exact-spelling programs
share immutable storage within a plan. See the [schema and regex contract](Documentation/Architecture/SchemaAndRegex.md)
and [public consumer interface](Documentation/ConsumerInterface.md).

## Generate verified schema examples

Add the optional `JSONSchemaExamples` product to your target alongside JSON and
JSONSchema, using version 1.6.0 or later. The generator is useful for deterministic test
fixtures, documentation samples and schema-driven tooling; it is a conservative
search, with complete native validation required for every returned value.

```swift
import JSONSchemaExamples

let exampleSchema = try JSONSchemaDocument(JSONParser().parse(
    #"{"type":"integer","minimum":9007199254740993}"#
))
let exampleGenerator = try JSONSchemaExampleGenerator(document: exampleSchema)
let schemaExample = try exampleGenerator.generate(seed: 42, profile: .minimal)
let exampleMinimum = try JSONNumber(parsing: "9007199254740993")
precondition(schemaExample.validation.isValid)
precondition(schemaExample.value.numberValue == exampleMinimum)
precondition(schemaExample.statistics[.evaluationWorkUnits] > 0)
```

Preparation owns a separate finite compilation/snapshot ledger. Each generation
shares one cumulative budget across discovery, staging, invalid candidates, native
validation and final trace hashing. Defaults/examples are hints; no defaults,
requiredness or format assertion are invented. A `$defs`-only document needs an
explicit root `$ref` to the desired definition. Registries remain offline and
immutable. `.demonstration` uses a versioned seeded synthetic corpus, without an
AI service or network access.

The result binds source, ordered corpus, policies, algorithm and complete trace
identities. Search exhaustion or unsupported construction can occur for satisfiable
schemas. Operational errors and cancellation terminate the call with no candidate
or successful report. Logical retention snapshots certification and conservative
staging reservations; it is not heap size or RSS. Read the [getting-started guide](Sources/JSONSchemaExamples/Documentation.docc/VerifiedCandidates.md),
[supported subset](Sources/JSONSchemaExamples/Documentation.docc/TypedConstruction.md),
[policies and limits](Sources/JSONSchemaExamples/Documentation.docc/PoliciesAndLimits.md)
and [current API contract](Documentation/Architecture/Release1.6/API.md).

## Apply transactional patches

```swift
import JSONPatch

let patch = try JSONPatch(operations: [
    .replace(path: JSONPointer(parsing: "/count"), value: 42)
])
let changed = try patch.applying(to: value)
let expectedChange = try parser.parse(#"{"count":42,"note":null}"#)
precondition(changed == .document(expectedChange))

let merged = try JSONMergePatch(.null).applying(to: value)
precondition(merged == .null)
```

RFC 6902 operations stage changes and admit each intermediate value before exposing
one complete result. A failure leaves the caller value unchanged. `test` uses exact
value equality; `move` removes its source before resolving its destination.
`JSONPatchResult.removed` means there is no root and differs from `.document(.null)`.
RFC 7396 null object members remove properties, while a root null replaces the root
with JSON null. See the [Patch contract](Documentation/Architecture/Patch.md).

## Pull streams and await sinks

```swift
import JSONStreaming

func inspectArray<Source: AsyncSequence>(_ source: Source) async throws -> UInt64
where Source.Element == JSONByteChunk {
    var elements: UInt64 = 0
    var completed = false
    for try await event in JSONTopLevelArraySequence(source) {
        switch event {
        case .element(let index, _):
            precondition(index == elements)
            elements += 1
        case .documentCompleted(let summary):
            precondition(summary.records == elements)
            completed = true
        }
    }
    precondition(completed)
    return elements
}
```

Each iterator pulls one owned chunk at a time with exclusive state and no detached
producer queue. Root-array elements and syntax events remain provisional until
completion. A document completes only after its closing syntax, trailing whitespace
and EOF. `JSONValueSequence` waits for its framing boundary before yielding a value;
`NDJSONValueSequence` rejects blank/malformed physical records and never skips them.
`JSONTextSequence` reads RFC 7464 `application/json-seq` texts; it treats unterminated
top-level scalars as possibly truncated and skips malformed texts only when asked.
Since 1.8.0, `JSONLocatedTopLevelArraySequence` drives the same root-array reader and
also yields each element's `JSONSourceSpan`: zero-based half-open UTF-8 byte offsets
in the complete stream, excluding whitespace and separators. It retains no original
bytes; keep an immutable source to slice raw records, and treat spans as provisional
until completion.

`JSONAsyncWriter` awaits acceptance of every bounded chunk. Error or cancellation
stops later pulls/writes; previously accepted bytes remain accepted. Stage them in a
caller-owned sink when publication must be atomic. Source allocations and sink code
are caller work. See [streaming](Documentation/Architecture/Streaming.md) and
[concurrency](Documentation/Architecture/Concurrency.md).

## Set finite limits and observe charged work

```swift
var limits = JSONLimits.conservative
limits[.inputBytes] = 1_048_576
limits[.workUnits] = 2_000_000
let report = try JSONParser(options: .init(limits: limits))
    .parseWithReport(Array(#"{"ready":true}"#.utf8))
precondition(report.result.objectValue?["ready"] == true)
precondition(report.statistics[.workUnits] > 0)
```

The 49 metrics cover document capacities, owned logical retention, compilation,
evaluation, regex, streaming, Patch and cancellation. `.balanced` is the default;
`.conservative` and `.offline` are also finite. Limits are inclusive and checked
before growth. Subsystem work is already included in aggregate work.

Composed owned operations share cumulative budgets. For separate public calls, carry
checked remaining work forward from successful reports and retain subsystem ceilings
separately. Treat an error or cancellation as terminal for the composition: a failed
call provides no successful accounting report, so retrying with a fresh full budget
would lose the cumulative bound. The [runnable downstream consumer](Tools/MCPReadiness)
demonstrates this with public APIs only; it does not establish MCP server conformance.

Logical retained bytes are reproducible accounting quantities, distinct from RSS,
heap size and caller retention. Work units describe owned primitive operations,
distinct from wall-clock deadlines or arbitrary caller instruction quotas. The finite
profiles remain initial policy with native boundary and calibration evidence, without
hard RSS or throughput guarantees. Read the [resource contract](Documentation/Architecture/ResourceLimits.md),
[machine-readable profiles](Documentation/Architecture/ResourceProfiles.json) and
[49-cap ownership matrix](Documentation/Qualification/LimitsMatrix.json).

## Standalone HTML

`JSONHTML` presents the exact value as ordered object forms, indexed array cards and
small scalar flow lists. The direct renderer defaults to interactive structured
inspection. Static presentation is script-free; syntax is an explicit alternate.

```swift
import JSON
import JSONHTML

let valueForHTML = try JSONParser().parse(#"{"amount":9007199254740993,"note":"**Hello** $x_i^2$"}"#)
let interactiveHTML = try JSONHTMLRenderer().renderWithReport(valueForHTML)
precondition(interactiveHTML.statistics.copyJSONBytes > 0)
let staticHTML = try JSONHTMLRenderer(options: .init(
    layout: .structured, presentation: .formatted, valueProfile: .complete)
).render(valueForHTML)
let syntaxHTML = try JSONHTMLRenderer(options: .init(
    layout: .syntax, presentation: .formatted)
).render(valueForHTML)
```

Inspection string prefixes are labelled and capped at 512 decoded scalars, 2048 UTF-8
bytes and 512 escaped-display scalars. Original values and full JSON source remain
accessible without JavaScript. Keys, numbers and node structure remain complete.
Copy/download use exact native writer bytes. Complete printing expands all values
independently of collapsed screen state or selected tab.

The bounded native preview dialect adds supported sRGB swatches, declared canonical
PNG/JPEG, star emphasis, inert links and atomic mini-math as MathML Core. It keeps
unsupported/malformed spans literal. There is no full Markdown/TeX engine, remote
media, raw markup or mandatory schema/browser dependency. Native image header admission
is distinct from browser raster decoding and process memory.

Prepared export defaults to static structured complete values and light colors;
JSON/text/Markdown/RTF bytes and strict JSON import retain their contracts. Explicit
Apple PDF consumes prepared HTML, awaits fonts/media and reports its backend and
page strategy. Generation and PDF preparation each have an explicit cumulative budget;
transport, receiver and opaque SDK work are separate.

Read the [structured preview guide](Sources/JSONHTML/Documentation.docc/StructuredPreviews.md),
[formatted syntax guide](Sources/JSONHTML/Documentation.docc/FormattedRendering.md),
[prepared export guide](Sources/JSONHTML/Documentation.docc/PreparedExport.md) and
[API/policy freeze](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.3/StructuredPreviews/APIAndPolicy.md).
The consolidated design revision is not a package release number. Version 1.6.0
adds these structured previews; choose the explicit syntax layout when upgrading
an application that requires the earlier syntax-first presentation.

## Documentation and examples

Choose a task in the [Developer guide](Documentation/DeveloperGuide/README.md):
Everyday, Control and Expert paths cover all thirteen library products through
standalone source-bound examples. The original task examples use the 1.11.0
API surface and were admitted in 1.12.0; the additional 1.12 guides require 1.12.0+.
Use the latest published 1.12.1 patch for new integrations.

Browse the [public documentation site](https://thorfuchs.github.io/Swift-JSON/):
[JSON](https://thorfuchs.github.io/Swift-JSON/JSON/documentation/json/),
[JSONSchema](https://thorfuchs.github.io/Swift-JSON/JSONSchema/documentation/jsonschema/),
[JSONSchemaExamples](https://thorfuchs.github.io/Swift-JSON/JSONSchemaExamples/documentation/jsonschemaexamples/),
[JSONStreaming](https://thorfuchs.github.io/Swift-JSON/JSONStreaming/documentation/jsonstreaming/),
[JSONPatch](https://thorfuchs.github.io/Swift-JSON/JSONPatch/documentation/jsonpatch/),
[JSONHTML](https://thorfuchs.github.io/Swift-JSON/JSONHTML/documentation/jsonhtml/),
[JSONBridges](https://thorfuchs.github.io/Swift-JSON/JSONBridges/documentation/jsonbridges/),
[JSONNavigation](https://thorfuchs.github.io/Swift-JSON/JSONNavigation/documentation/jsonnavigation/),
[JSONPath](Sources/JSONPath/Documentation.docc/JSONPath.md),
[JSONInspection](https://thorfuchs.github.io/Swift-JSON/JSONInspection/documentation/jsoninspection/),
[JSONTransform](https://thorfuchs.github.io/Swift-JSON/JSONTransform/documentation/jsontransform/),
[JSONValueDSL](https://thorfuchs.github.io/Swift-JSON/JSONValueDSL/documentation/jsonvaluedsl/) and
[JSONSchemaDSL](https://thorfuchs.github.io/Swift-JSON/JSONSchemaDSL/documentation/jsonschemadsl/).
The site tracks `main` and publishes only after the complete required Native CI matrix passes.
For the exact 1.12.1 interface, use its
[tagged source documentation](https://github.com/ThorFuchs/Swift-JSON/tree/1.12.1/Sources)
or download the [compiled DocC archive](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.12.1/Swift-JSON-1.12.1-DocC.tar.gz)
and [documentation manifest](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.12.1/Swift-JSON-1.12.1-DocC.MANIFEST.sha256).
Historical preparation receipts retain their original scope.

The [documentation index](Documentation/README.md) links the behavior contracts.
Release 1.12.1 includes fourteen catalogs: thirteen library references and the
[shared JSONDSLCore structure reference](https://thorfuchs.github.io/Swift-JSON/JSONDSLCore/documentation/jsondslcore/).
They provide public API references, focused guides, parameter descriptions and
failure contracts, compiled from native Swift public symbol graphs.
Build the source catalogs on a supported native host:

```sh
python3 Scripts/ci.py --lane docs
```

[Documentation tooling](Documentation/DocumentationTooling.md) describes outputs,
coverage checks and local viewing. README Swift examples are compiled and run by
[Examples/Consumer](Examples/Consumer). The public API contracts and generated
references describe observed interfaces; the source remains inspectable.

## Quality, performance and scope

[Native CI](https://github.com/ThorFuchs/Swift-JSON/actions/workflows/native.yml)
checks manifest/dependency boundaries, debug/release behavior, public consumers,
finite-cap probes, pinned independent suites, sanitizers, strict memory safety and
documentation. Receipts record actual commands, toolchains, source hashes and case
counts. Policy exclusions are reported separately from evaluated successes. See
[qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/README.md) and [CI](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/CI/README.md).

Performance is measured separately on native release builds. The released 1.0
streaming comparison is approximately **11% slower**, exceeding the unchanged 10%
review trigger, with its accepted disposition and measurement limits documented in
[performance notes](Documentation/Performance/README.md). Logical retention remains
separate from process RSS. Scalar scanning and plan-local immutable regex sharing
are the qualified choices. The separate E11 projection experiment remains historical; RFC 7464 JSON
text-sequence framing shipped in 1.10.0.
The 1.1 candidate's separate matched stream comparison is **15.76% slower**; its
[integrated review](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.1/IntegratedPerformance.md)
retains the accepted disposition. The [additional QA wave](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.1/QA.md)
records conformance coverage and the Base64 accounting correction.

For 1.11.0, the maintainer recorded an explicit release-specific exception for the
controlled-performance gate; it is not a pass. The 1.10.0 and 1.9.0 exceptions remain historical. Controlled Navigation performance G4 remains **HOLD**, with zero
accepted controlled timing samples. The original 1.7.0 Transform P4 exception and
incomplete historical sampling remain recorded for unchanged workloads; neither is a
new measured pass. No new speed, throughput, allocation-efficiency or RSS claim is made.
See the [1.12.1 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.12.1/Swift-JSON-1.12.1-qualification.json),
[1.12.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.12.0/Swift-JSON-1.12.0-qualification.json),
[1.11.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.11.0/Swift-JSON-1.11.0-qualification.json),
[1.10.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.10.0/Swift-JSON-1.10.0-qualification.json),
[1.9.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.9.0/Swift-JSON-1.9.0-qualification.json),
[1.8.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.8.0/Swift-JSON-1.8.0-qualification.json),
[1.7.1 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.7.1/Swift-JSON-1.7.1-qualification.json)
and [1.7.0 qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.7.0/Swift-JSON-1.7.0-qualification.json).

## Contributing, support and licensing

For optional agent assistance in an application using this package, see the
[developer kit](Documentation/AgentDeveloperKit.md). Kit 0.5.0 is a source candidate targeting exact
library 1.12.1 with 31 public recipes across thirteen libraries. Consult its
actual exact-tag execution and isolated agent qualification receipts before use; packaging alone is not runtime or publication qualification. In Claude Code, run `/plugin marketplace add ThorFuchs/Swift-JSON`
and then `/plugin install swift-json@swift-json`; Codex can use the same skill
folder. The earlier [0.1.0 preview downloads](https://github.com/ThorFuchs/Swift-JSON/releases/tag/developer-kit-v0.1.0)
remain pinned to 1.6.1. Public directory availability retains the limits
described in the kit guide.

Focused improvements, reproducible issues and documentation corrections are welcome.
Read [CONTRIBUTING](CONTRIBUTING.md) for the native development workflow:

```sh
python3 Scripts/ci.py --lane native
python3 Scripts/ci.py --lane safety
python3 Scripts/ci.py --lane docs
```

Use [GitHub Issues](https://github.com/ThorFuchs/Swift-JSON/issues) for public bugs
and feature discussion. Report vulnerabilities through
[GitHub private vulnerability reporting](https://github.com/ThorFuchs/Swift-JSON/security/advisories/new),
following [SECURITY](SECURITY.md); see [SUPPORT](SUPPORT.md) for maintenance and help.

Original code is licensed under [Apache-2.0](LICENSE). Adapted code and qualification
inputs retain their applicable [notices](NOTICE), [third-party notices](THIRD_PARTY_NOTICES.md),
[licenses](Licenses) and [extraction provenance](Documentation/Architecture/ExtractionManifest.json).

## Command-line tool (released in 1.5.0)

`swift-json` accompanies the thirteen libraries in 1.12.1. It provides strict
formatting, validation, Pointer selection, staged
Patch and qualified HTML/text/Markdown rendering. See the [CLI plan](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Plan.md)
and [foundation contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Foundation.md)
for command semantics, cumulative budgets and qualification boundaries. The pull
query increment adds navigation, generators, control, bindings and exact decimal
arithmetic; see the [query](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/QueryCore.md) and
[arithmetic](Documentation/Architecture/Release1.4/Arithmetic.md) contracts. The [advanced filter increment](Documentation/Architecture/Release1.4/Advanced.md)
adds lexical functions, reductions, bounded collections/strings, path mutation and
interpolation. Apple and Linux qualification is recorded in the release assets. Full CLI/WASI
execution and Apple model/schema helpers remain outside the qualified scope.

```sh
swift build -c release --product swift-json
.build/release/swift-json format --compact input.json
.build/release/swift-json validate --schema schema.json input.json
.build/release/swift-json render input.json --output inspection.html
```

### Run exact pull queries

Release 1.12.1 has thirteen libraries plus the executable, with no external root
dependencies. Build the selected source version
with Swift 6.4+ (`swift build -c release --product swift-json`), or use
`swift run swift-json help`. Native qualification requires a macOS/SDK 27+ host.

```sh
swift run swift-json query --compact '.items[] | select(.active) | .name' input.json
swift run swift-json stream check --framing ndjson records.ndjson
swift run swift-json render input.json --presentation static --output output.html
```

Numbers use bounded exact decimal arithmetic; repeating division requires explicit
`--division-scale N --rounding half-even`. Text and keys preserve decoded Unicode
scalars. Work is cumulative across compilation, inputs, filters and output. All
profiles are finite; logical retention is distinct from process RSS. The CLI is
a specified filter dialect with documented exclusions, rather than a blanket jq
compatibility claim. It never executes shell filters or fetches references.

See the [CLI reference](Documentation/Architecture/Release1.4/CLIReference.md),
[integration contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Integration.md) and
[acceptance ledger](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Acceptance.json).
The frozen 1.5.0 CLI reports `1.4.0-dev` and revision `unknown`, as disclosed in
its release notes. Version 1.10.0 reports `1.10.0` and a
deterministic source digest. The published 1.12.1 reports `1.12.1`
with its own regenerated source digest; see the [CLI guide](Documentation/CLI.md).
Versioned release assets identify the exact qualified platform and source scope.

### Offline provider fragments (available since 1.5.0)

The released CLI supports `swift-json schema provider openai-format schema.json --name summary`
and `openai-tool`. The public JSONSchema facade `OpenAIJSONSchemaBridge` checks a frozen strict
Responses base-model subset and returns native request fragments, with exact values and finite
cumulative reports. It makes no requests and never rewrites optional properties, keys or numbers.
Incompatibility exits1; operational errors remain errors. Apple schema/model bridges are separate.
See the [provider contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Providers.md) and
[compiled public consumer](Tools/CLIQualification/Sources/ProviderConsumer/Main.swift).

## Exact structural navigation

`JSONNavigation` adds many-node DFS preorder over a captured canonical document,
with insertion-order object members, increasing array indices and exact typed
locations. Physical and virtual scopes, explicit overlap/stop/pruning policies,
bounded metadata collection and coverage share one finite cumulative core budget.
Add the JSONNavigation product and import it explicitly. Existing one-node reads
remain in JSON. Full source admission precedes traversal option validation.
See the [compiled traversal guide](Sources/JSONNavigation/Documentation.docc/Traversal.md)
and [real external SwiftPM consumer](Tools/NavigationQualification). Navigation has
been opt-in since 1.6.0. Release 1.7.0 adds array inspection, snapshots and
structural projections in the separate JSONInspection product while preserving
the existing Navigation API.

## Inspect array evidence (available since 1.7.0)

Add the opt-in JSONInspection product and import it explicitly. Inspect a complete
array or a deterministic prefix without changing its exact values. Column counts
use observed object rows: present includes null, while missing excludes nonobject
rows. Prefix observations make no statement about an unseen suffix.

```swift
import JSONInspection

let shapeSource = try JSON.parse(#"[{"name":"Ada","note":null},{"name":"Grace"},false]"#)
let shapeReport = try JSONShapeInspector(document: JSONDocument(root: shapeSource))
    .inspectArray(sampling: .prefix(maximumRows: 2))
precondition(shapeReport.result.rowCoverage == .prefix(examined: 2, total: 3))
precondition(shapeReport.result.firstSeenColumns[1].explicitNull == 1)
precondition(shapeReport.result.firstSeenColumns[1].missing == 1)
precondition(shapeReport.statistics[.workUnits] > 0)
```

Full source admission still includes the unobserved suffix. Complete row evidence
can have restricted descendant traversal; structural rectangular width is not
numeric matrix or schema admission. See the [compiled evidence guide](Sources/JSONInspection/Documentation.docc/ArrayEvidence.md),
[public consumer](Tools/InspectionQualification) and [accounting contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/Inspection.md).

## Complete source-attached structural views (available since 1.7.0)

Opt-in JSONInspection combines array observations with a
complete parent-linked snapshot, selected physical tree views and strict sparse
all-object tables. Use core Pointer/read for one value and Navigation for many-node
traversal. Inspection keeps exact typed locations, source order and numeric/key
meaning. Sparse cells distinguish missing, explicit null and values; positive
prefix observations never certify the complete table.

Read the [compiled structural guide](Sources/JSONInspection/Documentation.docc/StructuralProjections.md),
[public consumer](Tools/ProjectionQualification) and [NAV8 source/API decision](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/NAV8Completion.md).
Every construction has one cumulative finite ledger. Reported cell, location,
value and span lookups are explicitly separate full-source-admitted operations;
fixed metadata reads retain their documented trusted-memory semantics.
Ordinals are snapshot-local trusted positions, not durable identity. Logical
retention is not RSS; G4 controlled performance remains HOLD, with no speed claim.
These APIs are available in 1.7.0 and are absent from the 1.6 maintenance line.

### Exact set and numeric matrix views

JSONInspection now includes immutable first-occurrence structural sets and completely
admitted exact numeric matrices. Sets preserve original representatives and scalar/decimal
identity; matrices retain original JSONNumber values and zero-width transpose metadata.
Every later member/cell read independently admits the whole captured source with finite
limits and an operation report. These are structural views; no set algebra, matrix
arithmetic or performance claim is included. See the [compiled public guide](Sources/JSONInspection/Documentation.docc/ExactProjections.md),
[independent consumer](Tools/ExactProjectionQualification) and [public boundary](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/NAV10/PublicAPI.md).
Batch access is outside the 1.7.0 API. Release 1.9.0 adds aggregate value
reads; see [bounded structural workflows](#bounded-structural-workflows-available-since-190).
Set/matrix algebra remains outside this wave.

## Source-bound directed graphs (available since 1.7.0)

JSONInspection provides an explicit directed simple
graph view of two disjoint physical arrays. An immutable `JSONGraphProfile` names
exact typed paths and direct string ID/endpoint keys. Checked construction rejects
duplicate scalar-exact IDs, dangling endpoints and repeated directed pairs; self
edges, cycles, reverse edges and isolates remain valid data. BFS returns the complete
reachable component in source-edge order or throws. Node/edge values and original
node spans stay attached to the captured source.

Each later read or query has its own explicit finite whole-source admission.
Build defaults to 10,000 nodes/50,000 edges; BFS defaults to 10,000 frontier,
visited and result entries. Storage and reducers stay private. Construction can
require quadratic work, and repeated reads re-admit the source. Logical retained
bytes are not RSS; controlled G4 performance remains HOLD with no speed claim.
See the [compiled graph guide](Sources/JSONInspection/Documentation.docc/SourceBoundGraphs.md)
and [standalone public consumer](Tools/GraphPublicQualification). The graph API is
part of JSONInspection; it has no separate product, mutable graph or serializer.

## Public transformation library (available since 1.7.0)

JSONTransform exposes the existing query compiler and pull VM
without CLI imports. The CLI uses the same engine. Plans are immutable and Sendable;
scoped handles share one cumulative ledger and invalidate on scope exit. The public
[guide](Sources/JSONTransform/Documentation.docc/ScopedTransforms.md) and
[standalone consumer](Tools/TransformQualification) document the accepted API.
The [published qualification receipt](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.7.0/Swift-JSON-1.7.0-qualification.json)
records actual release-source and exact-tag consumer checks, platform scopes and
the explicit performance exception. Transform is available from 1.7.0 and is absent
from the 1.6 maintenance line.

## Bounded structural workflows (available since 1.9.0)

Use `JSONInspectionBatch.values(at:maximumRequests:)` for ordered typed paths,
`JSONStructuralSnapshot.values(for:maximumRequests:limits:)` for snapshot ordinals,
and `JSONConfiguredStore.values(at:maximumRequests:limits:)` for record positions.
Each complete batch admits the source once and shares one finite ledger, preserves
request order and repeats, and either returns every result or throws. Missing is
an error; explicit JSON null remains a value. Empty batches still admit the source.
`JSONInspectionBatch.optionalValues(at:maximumRequests:)` instead returns nil for an
absent member or an index past the end, and still throws for every other problem.

Build a read-only store with `JSONStoreBuilder` and an explicit `JSONStoreProfile`.
Collection paths, ID fields and reference fields are configured. Each collection
declares string IDs (exact scalars, never normalized) or integer IDs (exact
mathematical value, so `7` and `7.0` are the same ID); kinds never convert.
`lookup(collection:id:limits:)` takes `"a"` or `42` and distinguishes a missing ID
from an unknown collection. Refusals carry a typed phase and capacity. `follow(from:bounds:limits:)` returns a complete BFS
closure, with finite depth/frontier/visited/result caps and no truncated success.
Positions are local to one immutable store and cannot be forged or rebound.

Run the [public SwiftPM example](Examples/BoundedWorkflows) with
`swift run --package-path Examples/BoundedWorkflows BoundedWorkflows`.
The [DocC guide](Sources/JSONInspection/Documentation.docc/BoundedWorkflows.md)
explains separate operation reports, caller work and logical retention. The API
is additive; no persistence, network resolver or performance improvement is claimed. JSONTransform's `selectIndices(in:)` returns the selected
population indices in one call; see [indexed selection](Sources/JSONTransform/Documentation.docc/IndexedSelection.md).

The [cross-product guide](Sources/JSONInspection/Documentation.docc/BoundedWorkflowRecipes.md)
and [runnable example](Examples/BoundedWorkflows/README.md) show schema validation,
read-only store interpretation, transformation and checked rebuilds after Patch.
Its separate capacity mode records owned-work/retention counters and fixture hashes;
it makes no timing, RSS or default joint-capacity claim. Developer kit 0.2.0
includes compiled store, batch and Transform selection recipes for 1.9.0.

## Related projects

Companion open-source projects in the Swift ecosystem. Each repository has its own
release, support and qualification boundaries; these links do not imply a package
dependency or joint release qualification.

| Project | Focus |
| --- | --- |
| [Swift-SQLite](https://github.com/ThorFuchs/Swift-SQLite) | SQLite-backed persistence in Swift |
| [Swift-MCP-Server](https://github.com/ThorFuchs/Swift-MCP-Server) | Model Context Protocol core |
| [Swift-MCP-Server-HTTP](https://github.com/ThorFuchs/Swift-MCP-Server-HTTP) | HTTP transport for MCP |
| [Swift-MCP-Examples](https://github.com/ThorFuchs/Swift-MCP-Examples) | MCP integration examples |
| [Swift-YAML](https://github.com/ThorFuchs/Swift-YAML) · [Swift-TOML](https://github.com/ThorFuchs/Swift-TOML) · [Swift-CSV](https://github.com/ThorFuchs/Swift-CSV) | Companion data-format projects; see each repository for current maturity |
| [Swift-Liquid](https://github.com/ThorFuchs/Swift-Liquid) · [Swift-MD](https://github.com/ThorFuchs/Swift-MD) | Template and Markdown processing |
