# Version and product selection

Kit 0.6.0 targets exactly library 2.2.0, commit
`1423940e2651737b601f52d991e07546a9546650`, tree
`bbb0d81d5c13a79711faa6c9102b40e0de2e9e67`, and Swift-JSON-Macros 2.1.0, commit
`fd738c9aa6b4ed40d5d233acdb9502bb49088d36`.
The repositories are https://github.com/ThorFuchs/Swift-JSON.git and
https://github.com/ThorFuchs/Swift-JSON-Macros.git.
Inspect Package.swift and Package.resolved as text before selecting a recipe.
Preserve an existing range, tag or revision unless its change was requested.

A new consumer normally declares `from: "2.2.0"`; `from: "2.0.0"` resolves the same
release but does not promise the additions of 2.1 and 2.2. The
[executable manifest](../assets/consumer/Package.swift) uses `exact: "2.2.0"` for a
reproducible check and shows language mode 6, the minimums and all fifteen product
spellings. Add only needed products to a real target.

## Products and dependencies

JSON is the core. Schema depends on JSON and a private regex runtime. Examples,
SchemaDSL, CodeGen and FoundationModels depend on JSON and Schema. Streaming, Patch,
Rendering, Bridges, Inspection and ValueDSL depend on JSON. JSONPath adds the private
regex runtime, Transform a private filter runtime. Commands links the engine of the
CLI and with it most products. The root package has no external dependencies.
JSONDSLCore and private runtimes are not products and are never imports.

Swift-JSON-Macros is its own package because macros need swift-syntax (602 to 604):

| Product | Gives | Re-exports |
| --- | --- | --- |
| JSONMacros | `@JSONCodable`, `@JSONName`, `#json` | JSON |
| JSONPathMacros | `#jsonPath` | JSONPath |
| JSONSchemaMacros (2.1.0) | `@JSONSchema`, `@JSONConstraint` | JSONSchema |

For servers there are adapters with their own versions:
[Vapor](https://github.com/ThorFuchs/Swift-JSON-Vapor) and
[Hummingbird](https://github.com/ThorFuchs/Swift-JSON-Hummingbird). Read their README;
this kit does not check them.

## What each release added

Use this table when the resolved version is older than 2.2.0. An API listed
for a later release is absent from an earlier one; do not add an import or
upgrade the dependency to satisfy the request without the user's decision.

| Release | Additions a consumer can import |
| --- | --- |
| 1.6.1 | JSON, JSONSchema, JSONSchemaExamples, JSONStreaming, JSONPatch, JSONHTML, JSONBridges, JSONNavigation |
| 1.7.0 | JSONInspection (shape evidence, snapshots, projections, sets, matrices, graphs), JSONTransform, JSONValueDSL, JSONSchemaDSL |
| 1.8.0 | `JSONLocatedTopLevelArraySequence` with UTF-8 byte spans |
| 1.9.0 | `JSONInspectionBatch`, `JSONStoreBuilder` / `JSONConfiguredStore`, Transform source definitions and `selectIndices`; macOS 15 / iOS 18 minimums |
| 1.10.0 | JSONCanonicalWriter, JSONEnvelope, `JSONPatch.difference`, `renderDifference`, JSONTextSequence and its writer |
| 1.11.0 | JSONPath (RFC 9535), Detailed schema diagnostics |
| 1.12.0 | `…WithReport` and plan conveniences, typed location/Pointer interoperability, structured diagnostics, `collectComplete`, rendering presets, `jsonpath` command |
| 1.12.1 | Token-start offsets for malformed numbers, scalar EOF repair; no added API |
| 1.13.0 | `JSONSHA256`, `JSONHTMLPreviewModel`; tvOS 18, watchOS 11 and visionOS 2 minimums |
| 1.14.0, 1.14.1 | Faster parsing and accounting, schema annotation fixes, Swift 6.2; no added API |
| 2.0.0 | The API of this kit: see [migration](migration.md). New: `JSON.Decoder`/`JSON.Encoder`, direct model coding, literals and subscripts, JSONC, typed throws, byte collections and `into:`, `decoded(as:)`, JSONFoundationModels, `isFloatingPoint` |
| 2.1.0 | `JSONMergePatch.difference`, `matching: .key`, I-JSON profile, JSONCommands, prebuilt programs; commands `diff`, `inspect`, `capabilities`, `completions` |
| 2.2.0 | `JSONSchemaInference`, JSONCodeGen, provider profiles for Anthropic, Gemini and MCP, `JSONSchemaOptions.compatibility`; commands `schema infer`, `types`, `schema example` |

Releases up to 1.8.0 require macOS/iOS 27 deployment targets, releases up to 1.13.0
Swift 6.4. The kit executes its recipes against 2.2.0 only; the other rows are version boundaries.

## Platforms and documentation

2.2.0 needs Swift 6.2+ in language mode 6 and declares macOS 15, iOS/iPadOS 18,
tvOS 18, watchOS 11 and visionOS 2. tvOS, watchOS and visionOS are compile-time
evidence. JSONRendering's WebKit PDF backend needs OS 26 and reports
`backendUnavailable` earlier. The framework half of JSONFoundationModels needs OS 26;
its schema check runs everywhere. Library Linux scope is 64-bit Ubuntu 24.04/glibc.
wasm32-unknown-wasip1 has its own core scope; it is not browser, Embedded Swift or
full CLI support. Recipe execution on one platform does not qualify every host.

The [2.2.0 release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/2.2.0)
has fifteen libraries and a CLI. The
[documentation website](https://thorfuchs.github.io/Swift-JSON/) documents the latest
stable release, which can be newer than the consumer's version; prefer the immutable
source links in the compatibility map or the resolved checkout for exact signatures.

An unfamiliar version/revision is **unverified by this kit**, not automatically
incompatible. Read matching installed source/public declarations and compile the
adaptation. Keep that evidence distinct from the exact 2.2.0 recipe result.
