# Changelog

## Unreleased

- Dictionary literals and JSON Pointer literals no longer trap in a cancelled task. `intValue`, `doubleValue`, `json[pointer:]` and `description` return the same values there as anywhere else; before, they returned nil or a placeholder. Throwing operations still report cancellation.
- New `JSONStrictSchema`: rewrites a schema for services that demand every property, such as OpenAI's strict output and strict tools. An optional property becomes required and accepts `null`, `restore(_:)` turns the answer back into a value of the original schema, also inside `anyOf`, and `changes` lists every difference. An object without properties, such as a tool without parameters, gets an empty `required`. A schema where this could alter a rule is refused with its location. `JSONProviderSchema` still never rewrites anything itself ([ADR 0027](Documentation/Decisions/0027-strict-schemas.md)).
- `JSON.generatedContent()` accepts a number on its own, such as `5`. Before, it threw `incompleteContent`, because Foundation Models treats a number at the end of its text as unfinished.
- `JSONFoundationModels` now has tests with Apple's own types: `Generable` values, `GeneratedContent` and `GenerationSchema`. They need macOS 26 or later and no model.
- New product `JSONCBOR` for CBOR (RFC 8949). `CBOR` is a value close to the wire format, with byte strings, tags, keys of any kind and integers apart from floating-point values; `cbor.number` reads every number exactly, also big integers and decimal fractions. `CBOR(_:options:)` and `JSON(_:options:)` convert: JSON to CBOR loses no value, CBOR to JSON refuses what JSON cannot hold unless `CBORToJSONOptions` chooses a substitute. `CBOR.Encoder` and `CBOR.Decoder` code `Codable` models, with integer coding keys as integer map keys. Deterministic encoding (section 4.2.1) can be written and required, and `CBORParser.parsePrefix(_:)` reads an item with more data behind it. New commands `swift-json cbor encode` and `cbor decode`, also as `JSONCommand.cborEncode(deterministic:numbers:)`, `cborDecode(deterministic:substitutes:layout:)` and `cborNotation()` ([ADR 0026](Documentation/Decisions/0026-cbor.md), #169).
- A schema that is an identical copy of a built-in Draft 2020-12 meta-schema, with its official `$id`, now compiles and stands in for the built-in copy, as in Bowtie's meta-schema benchmark. Before, it failed with an identifier conflict. A different document under an official identifier still fails.
- The nine Draft 2020-12 meta-schemas are compiled into `JSONSchema` instead of shipped as a resource bundle. A cold compile runs about 20% fewer instructions (`{}`: 34.4 to 27.6 million on Linux x86_64), programs and the `swift-json` archive no longer need the `Swift-JSON_JSONSchema` bundle next to the binary, and WASI needs no preopen for them. The vendored files and their SHA-256 pins stay; a test checks the compiled copy against both. No public API change ([ADR 0025](Documentation/Decisions/0025-embedded-meta-schemas.md)).
- Finding the fragment of a schema URI scans bytes instead of characters. A cold compile of `{}` runs about 10% fewer instructions, the OpenAPI schema about 5% fewer. Results are unchanged.
- Developer Kit 0.6.0: the agent skill, its recipes and its validation now target Swift-JSON 2.2.0 and Swift-JSON-Macros 2.1.0 instead of 1.12.1. It adds a migration reference for 1.x consumers and recipes for the features of 1.13 to 2.2. The kit is released separately from the library (#157).
- Codable encoding and decoding use optimized native paths. `JSONWriter.encode` and `JSON.Encoder` can write primitive values directly; caller-defined child values that can retain their encoders or containers stay mutable in invocation-owned boxes until final serialization. Writes through retained containers during the active invocation, reentrant parent writes and repeated keys are covered by differential tests against the native value-tree path. Tight work ceilings select the tree path without replaying caller callbacks. Earlier comparative Linux benchmark figures in PR #262 predate the compatibility and safety corrections and are not final measurements of this implementation. No public API change.

## 2.2.0 — Schemas and Swift types from data (2026-12-27)

Minor release: additions only, the 2.0 API is unchanged. Release notes: [2.2.0](Documentation/ReleaseNotes/2.2.0.md).

- New `JSONSchemaInference.infer(from:options:)`: derives a JSON Schema 2020-12 from one document or many records, also from an asynchronous sequence. Every sample is valid against the result. Options add closed objects, `format`, `enum`, bounds, examples and `prefixItems`. New command `swift-json schema infer`, also as `JSONCommand.inferSchema(options:)` ([ADR 0019](Documentation/Decisions/0019-schema-inference.md), #183).
- New product `JSONCodeGen`: `JSONSwiftGenerator` writes Swift `Codable` types for a JSON Schema, with nested structs, optionals, string enums, `CodingKeys` in Swift style and `Date`, `UUID` and `URL` for formats. What Swift types cannot express becomes a `JSON` value with a comment. New command `swift-json types`, for data or with `--from-schema`, also as `JSONCommand.types(framing:enumLimit:formats:options:)` and `typesFromSchema(options:)` ([ADR 0020](Documentation/Decisions/0020-swift-type-generation.md), #184).
- `JSONProviderSchema` checks schemas for Anthropic (output formats and strict tools), Gemini (response formats) and Model Context Protocol tools, next to OpenAI. New issue codes name keywords that a service accepts without enforcing, unsupported combinations, patterns and recursion. `fragment(_:registry:)` and `fragmentBytes(_:registry:)` serve the profiles without a name. New commands `swift-json schema provider anthropic-format`, `anthropic-tool`, `gemini-format` and `mcp-tool` ([ADR 0022](Documentation/Decisions/0022-provider-profiles.md), #230).
- New command `swift-json schema example`: writes a value that the validator accepted for a schema. `--seed` varies it, `--provenance` adds the verdict, seed and digests, and separate codes tell a schema that accepts nothing from an unsupported construction and a search without result. Also as `JSONCommand.schemaExample(seed:resources:assertsFormats:provenance:layout:)` ([ADR 0021](Documentation/Decisions/0021-schema-example-command.md), #163).
- Schema references resolve by RFC 3986 without Foundation, with the same result on every platform. This fixes `"$ref": ""`, the reference to the whole resource, which failed with `schemaCompilation.identifier` ([ADR 0023](Documentation/Decisions/0023-schema-uri-resolution.md), #158).
- Compiling a JSON Schema is up to twice as fast. Bowtie's benchmarks (one compile and one validation per fresh process, Linux x86_64) take 5.4 to 6.3 instead of 11 to 12 ms for nested schemas, 21 instead of 46 ms for the OpenAPI schema and 830 to 880 instead of 1,100 to 1,150 ms for a 5 MB schema with 100,000 unknown keywords. The built-in meta-schemas are no longer checked against the official meta-schema on every compile: they are pinned by SHA-256, and a test checks them. Repeated identifiers are parsed once per compile, schema locations are found through an index, the schema size is computed instead of written out, and evaluation no longer copies whole frames. Verdicts, issues and annotations are the same; the reported work units and retained bytes of a compile are lower.
- New opt-in `JSONSchemaOptions.compatibility`, empty by default: `.legacyDependencies` evaluates the Draft 7 `dependencies` keyword (an array entry like `dependentRequired`, a schema entry like `dependentSchemas`), and `.historicDialects` processes a resource whose `$schema` names Draft 7 or Draft 2019-09 under that draft's keywords, for example a Draft 2020-12 schema that references a Draft 7 one. What Swift-JSON would read differently from such a draft (array-form `items`, `$recursiveRef`, `$recursiveAnchor`) still fails compilation, and nothing is retrieved online. With both, the official optional `dependencies-compatibility` and `cross-draft` tests pass. Without them nothing changes ([ADR 0024](Documentation/Decisions/0024-earlier-draft-compatibility.md)).
- CI now runs `swift-json` in chained workflows, checks the failure behavior of every declared command and option, interrupts record streams and compares filters with `jq` (`Scripts/qualify_cli_workflows.py`, #164).

## 2.1.0 — Command line and changes (2026-12-25)

Minor release: additions only, the 2.0 API is unchanged. Release notes: [2.1.0](Documentation/ReleaseNotes/2.1.0.md).

- New product `JSONCommands`: the `swift-json` commands in-process, with the exact output, diagnostics and exit status of the executable, on documents and named files in memory. The executable is now a thin wrapper around the same engine ([ADR 0013](Documentation/Decisions/0013-cli-commands-library.md), #182).
- JSON Schema validation of records is about four times as fast (5,000 records with seven described properties each: 34 instead of 142 ms on Linux x86_64), and compiling a schema executes about 40% fewer instructions. Members and items whose schema only asserts are now decided without an evaluation frame, a node schedules only the keywords it declares, and evaluated locations are recorded only when the plan contains `unevaluatedProperties` or `unevaluatedItems`. Verdicts, issues, annotations and their order are the same; the reported work units, annotation entries and peak retention are lower.
- New `JSONMergePatch.difference(from:to:options:)`: computes the RFC 7396 merge patch between two values, the counterpart of `JSONPatch.difference`. A target with a new or changed `null` member cannot be expressed and fails with the new code `JSONFailure.Code.unrepresentableNull` instead of producing a wrong patch (#167).
- New `JSONPatch.difference(from:to:matching:options:)` with `JSONArrayMatching.key("id")`: array records are matched by an identifying member, so reordered records become the fewest possible `move` operations instead of rewriting every element. Without `matching` the output is unchanged (#204).
- New command `swift-json diff BEFORE AFTER` with `--match-key KEY` and `--merge`, also as `JSONCommand.diff(to:as:check:)` ([ADR 0014](Documentation/Decisions/0014-computed-diffs.md)). With `--check` it exits 1 when the documents differ and still writes the patch (#161).
- `swift-json patch --merge` applies an RFC 7396 merge patch, also as `JSONCommand.mergePatch(_:)` (#161).
- New commands `swift-json inspect shape` and `swift-json inspect structure`: the first counts row kinds and member names of an array, the second lists the nodes of a document with JSON Pointer, kind, depth and child count. Both write a version 1 report that states its coverage, also as `JSONCommand.inspectShape(at:maxRows:)` and `inspectStructure(at:maxDepth:maxNodes:)` ([ADR 0015](Documentation/Decisions/0015-inspect-reports.md), #162).
- `swift-json jsonpath`, `stream cat` and `stream array` accept `--number-style preserved|normalized`, so a pipeline can keep the source spelling of numbers (`2.50`, `1E3`). The default stays `normalized`. Also as `numberStyle:` of `JSONCommand.jsonPath` and `stream` (#203).
- New opt-in I-JSON profile (RFC 7493): `JSONParsingOptions(interoperability: .iJSON)` and the same option for writing, streaming, NDJSON, `JSON.Decoder` and `JSON.Encoder` refuse numbers that do not survive binary64, such as `9007199254740993` or `1e400`, and Unicode noncharacters. `JSONInteroperability` can also accept lost digits or require an object or array as root. Refusals have the new category `JSONFailure.Category.interoperability`. On the command line `format`, `validate` and `stream` accept `--i-json`, also as `JSONCommand.requiringIJSON()` ([ADR 0016](Documentation/Decisions/0016-i-json-profile.md), #168).
- New command `swift-json capabilities --json`: describes every command, option, accepted value, default and exit status of the build as one version 1 object, also as `JSONCommand.capabilities()`. New command `swift-json completions bash|zsh|fish` writes a completion script. The parser, `help`, both commands and the `features` list now share one command table; accepted command lines and exit statuses are unchanged ([ADR 0017](Documentation/Decisions/0017-cli-command-table.md), #160).
- Releases now include the `swift-json` program for macOS (Apple silicon) and Linux (arm64, x86_64), with checksums and completion scripts. The macOS program is notarized by Apple, the Linux archives carry signed build provenance. It runs without Swift; Linux needs glibc 2.34 or newer ([install](Documentation/CLI.md#install-without-swift-21), [ADR 0018](Documentation/Decisions/0018-prebuilt-cli-programs.md), #160).
- The [documentation website](https://thorfuchs.github.io/Swift-JSON/) has a new landing page, a gallery of checked examples, a grouped module overview and a common header on every DocC page. It now documents the latest stable release instead of `main`, with source links to the tagged commit (#226, [ADR 0012](Documentation/Decisions/0012-stable-documentation-site.md)). Existing addresses keep working.
- The website and README introduce the Swift JSON family: Macros, Vapor and Hummingbird, each with its own documentation website.

## 2.0.2 — Faster parsing with source positions (2026-12-24)

Patch release: no API changes. Release notes: [2.0.2](Documentation/ReleaseNotes/2.0.2.md).

- `JSONParser.parseDocument` uses the buffer parser that `parse` has used since 2.0, so parsing with source positions is about five times as fast (a 2 MB document with 75,000 positions: 31 instead of 170 ms on Linux x86_64). Values, positions, their order and syntax errors are the same; the reported work units are lower, and input over the `inputBytes` limit now reports its full size as attempted usage, as `parse` does.

## 2.0.1 — JSON Schema annotation fixes (2026-12-21)

Patch release: no API changes. Release notes: [2.0.1](Documentation/ReleaseNotes/2.0.1.md).

- Fix two JSON Schema annotation bugs found by the official annotation test suite through Bowtie: `contentSchema` is no longer reported as an annotation when `contentMediaType` is absent (Validation 8.5), and annotations collected while evaluating `propertyNames` no longer appear on the object's property values, in both basic and detailed output. Validation verdicts and errors are unchanged.
- Accept a `$schema` below a resource root when it repeats the dialect already in effect, instead of failing compilation. Bowtie's smoke check sends `{"$schema": D, "not": {"$schema": D}}` to every implementation. Draft 2020-12 section 8.1.1 says `$schema` MUST NOT appear there, so a different dialect at that position still fails with a dialect error and can never change vocabularies.

## 2.0.0 — Foundation speed, a Swift-native API, JSONC (2026-12-21)

Final release of 2.0: the 2.0.0-beta.1 API plus one addition. Release notes: [2.0.0](Documentation/ReleaseNotes/2.0.0.md). Everything that changed from 1.x is listed under 2.0.0-beta.1 below and in the [migration guide](Documentation/Migration/2.0.md).

- New `JSONNumber.isFloatingPoint` (additive): true for numbers built from a `Double` or `Float` (Codable encoders, `fromFiniteDouble`) and for parsed tokens with a fraction or exponent. The mark survives `JSON` values and the native decoder; equality, hashing and written spelling are unchanged, and `JSONNumber` stays 40 bytes (`originalLexeme` is now a computed property, [ADR 0011](Documentation/Decisions/0011-floating-point-identity.md), #219). Lets template engines such as Swift-Liquid print `2.0` for a Double again.
- Negative zero: an encoded `Double`/`Float` `-0.0` keeps the lexeme `-0.0`, and `-0`/`-0.0` decode to negative zero as with Foundation (2.0.0-beta.1 returned positive zero).
- Migration guide: `compileWithReport` replacements for JSONSchemaCompiler and JSONTransformProgram, cancellation in catch chains, Double lexeme change.
- Migration guide: documents that `JSONExportDocument.prepareWithReport` and `preparingPDFWithReport` keep their report methods in 2.0.
- README points to 2.0.0 as the latest release.
- `JSONTransformFailure.Category`, `JSONSchemaCompilationFailure.Category` and `JSONSchemaEvaluationFailure.Category` stay exhaustive enums and are frozen for 2.x (documented in the migration guide and on the types).

## 2.0.0-beta.1 — Foundation speed, a Swift-native API, JSONC (2026-12-19)

First beta of 2.0; it freezes the public API ([baseline](Documentation/Architecture/PublicAPI.txt)). Until 2.0.0 only additions and fixes land. Release notes: [2.0.0-beta.1](Documentation/ReleaseNotes/2.0.0-beta.1.md).

Swift-JSON 2.0 changes the public API on purpose. Each change and the edit a 1.x
client needs is in the [migration guide](Documentation/Migration/2.0.md).

### Breaking changes

- Products: JSONNavigation merged into JSONInspection; JSONHTML renamed JSONRendering (#181). JSONBridges is Foundation interop only; numeric initializers moved into core; `OpenAIJSONSchemaBridge` became the provider-neutral `JSONProviderSchema` ([ADR 0007](Documentation/Decisions/0007-provider-schema-and-bridges.md), #209). The core builds on FoundationEssentials.
- Typed DSLs: `JSON.makeObject`/`JSON.makeArray` with `JSONField`/`JSONElement`, schema components such as `JSONObjectSchema` and `JSONProperty` ([ADR 0003](Documentation/Decisions/0003-typed-dsls.md), #187).
- Failure codes, categories and operation domains are open `RawRepresentable` structs; a `switch` needs a `default` (#193).
- Cancellation is `JSONFailure.cancelled` (category `.cancellation`) instead of `CancellationError`; pure operations (parser, writer, canonical writer, Pointer, Patch, Merge Patch, JSONPath evaluation) declare `throws(JSONFailure)` (#209).
- One method per operation: the `…WithReport` twins are gone (except export and PDF preparation); pass `statistics: &statistics` or use `JSONOperationReport.collecting` (#194, #196).
- Plain decimal number spelling and Foundation-compatible `Decimal`/`URL` coding (#165; details below).
- Reported work counters such as `workUnits` are implementation-defined and changed with the performance rebuild; limits, failure categories and verdicts are unchanged.

### New

- Lower the toolchain floor to Swift 6.2: the manifest declares `swift-tools-version: 6.2` ([ADR 0010](Documentation/Decisions/0010-swift-6.2-floor.md)). A few spellings that Swift 6.2 rejects or crashes on were changed without behavior changes (`JSONSHA256.finalize`, the schema example transport, `TransformRuntimeContext.init`, a key-hash loop, redundant `as JSONFailure` casts in tests). A new CI workflow builds and tests on Swift 6.2.0 and 6.2.3, debug and release.
- Foundation-style `JSON.Decoder`/`JSON.Encoder` and `JSON.decode`/`JSON.encode` on shared `JSONCodingOptions`, with date, data, key and non-finite strategies ([ADR 0006](Documentation/Decisions/0006-foundation-style-coding.md), #209).
- Value ergonomics: dictionary and string literals, `[key]`/`[index]`/`[pointer:]` subscripts, `intValue`/`doubleValue`, `description`, `JSONNumber: Comparable` (#190).
- Byte collections as parser and decoder input; `into: inout [UInt8]` writer and encoder output (#209).
- Async sequences with `next(isolation:)`, `JSONByteBlock` sources, `.decoded(as:)` and `JSONAsyncWriter.chunks(of:)` (#209).
- `JSON: Transferable` in the core product where CoreTransferable exists (#188).
- Direct model coding through `JSONReader`/`JSONEmitter` for `@JSONCodable` models ([ADR 0005](Documentation/Decisions/0005-direct-model-coding.md), #195, #199).
- Opt-in JSONC input (#140, [ADR 0002](Documentation/Decisions/0002-jsonc-input-dialect.md)).
- New product `JSONFoundationModels` ([ADR 0008](Documentation/Decisions/0008-foundation-models-bridge.md), #179): `JSON(generatedContent)` reads completed Foundation Models output exactly, `json.generatedContent()` refuses values the framework would round (binary64 numbers, merged keys), `GenerationSchema(jsonSchema:)` builds a generation schema from a compiled JSON Schema (also from JSONSchemaDSL) and `schema.jsonSchema()` exports the JSON Schema of a `@Generable` type for validation. `JSONGenerationSchemaProfile.check` names the first declaration guided generation cannot use, on every platform.
- Public API baseline `Documentation/Architecture/PublicAPI.txt`, checked by the docs lane from 2.0.0-beta.1 on ([ADR 0009](Documentation/Decisions/0009-public-api-baseline.md), #200).

### Performance and Codable details

- Hash `JSONSHA256` about 8x faster: input and work are charged once per 64-byte block run instead of two meter calls per byte and one per compression round, whole blocks load as words, and the compression runs on unchecked buffers. Charged totals, failure points before growth, cancellation spacing and digests are unchanged (a test pins the totals to the old per-byte formula for any split or non-contiguous input). Linux, release, 8 MiB: 489 ms -> 58 ms.
- The work meter classifies the operation domain once instead of on every charge (#205): parse twitter 139M -> 73M instructions, direct decode 81M -> 40.5M.
- Make the private work meter cheap on its hot path: fixed raw ledgers instead of copy-on-write arrays, inlined fast paths for `work`, `charge`, `require` and `retain`, and no dynamic exclusivity tracking for invocation-confined state. Cancellation is observed once per `cancellationQuantum` of work and at each public builder append, no longer on every `retain`.
- Charge byte runs in bulk instead of one meter call per byte (input copy, text admission, writer and payload copies, Base64, numeric digits, HTML, Schema URIs). Long text comparisons charge per cancellation quantum.
- Reported `workUnits` and related counters change accordingly; limits, failure categories and verdicts are unchanged. Linux, release, 274 KB feed: Codable decode 123 ms -> 27 ms, encode 130 ms -> 29 ms, parse 44 ms -> 14 ms.
- JSON Patch keeps a running footprint of the staged document (nodes, text, retained bytes, exact compact output size) and updates it only along each operation's edited paths, instead of re-admitting and re-sizing the whole document after every operation. A patch now costs O(operations x edited paths) rather than O(operations x document). Added values are admitted at their insertion depth. 50 replace operations on a 54 KB document: 380 ms -> 0.6 ms. Patch `workUnits` shrink accordingly; capacities and failures are unchanged.
- `JSONWriter.encode` no longer admits the freshly encoded tree a second time before writing; node and text ceilings are no longer charged twice for one encode.
- Encode unkeyed Codable containers in linear time: appending an element no longer copies and re-charges every earlier element. Encoding 10,000 coordinate pairs drops from 2.2 s to 0.28 s on Linux; reported `workUnits` for arrays shrink accordingly.
- Parse complete documents with a new buffer parser instead of feeding the byte-at-a-time token machine. Each token is lexed with tight loops over the input, the work meter is charged once per token or run, and values are built directly, with one exact-key index per object for both duplicate detection and the result. Grammar, failure codes, byte offsets and per-byte ceilings are unchanged; a differential test holds the new parser to the token machine on 20,000 generated, partly malformed inputs. Streaming adapters keep the token machine. Linux, release, 274 KB feed: parse 14 ms -> 5.9 ms, Codable decode 27 ms -> 12 ms; 10,000 coordinate pairs: parse 20 ms -> 14 ms.
- Charge number parsing and key hashing in bulk instead of per byte or digit. `numericWorkUnits` per number drop accordingly, so large coordinate files fit the `.balanced` numeric quota more easily.
- Write complete values with a new buffer writer instead of pulling one byte at a time from the writing cursor. Strings with nothing to escape are copied as one run, and output is charged per run. Bytes, failures and the `outputBytes` failure point are unchanged for every writing option; a differential test holds the new writer to the cursor on 8,000 generated values. Streaming sinks, HTML and canonical writing keep the cursor. Linux, release, 274 KB feed: Codable encode 29 ms -> 13 ms; 10,000 coordinate pairs: 85 ms -> 39 ms.
- Store numbers whose normalized coefficient has at most 19 digits inline, without a digit array. Equality, hashing and every `components` reader keep the same meaning.
- Convert numbers to `Double` and `Float` without decimal text where possible: Clinger's exact fast path, and Eisel-Lemire (128-bit powers of five, generated by `Scripts/generate_powers_of_five.py`) for every other `Double` with an inline coefficient. Results are bit-identical to the text conversion (differential test on 15,000 numbers, including subnormals, underflow and overflow). `.exact` conversion now proves exactness without the bignum loop when the fast path applies.
- Encode `Float` and `Double` without a dynamic cast, and parse `String` number tokens in one forward pass; charges and failures equal the generic parse.
- `numericWorkUnits` charged by number conversion changed (implementation-defined). Linux, release, 10,000 coordinate pairs: Codable decode 47 ms -> 26 ms, parse 14 ms -> 9 ms; 274 KB feed parse 5.9 ms -> 4.2 ms.
- Encode Codable scalars without a child encoder: typed and generic `encode` calls for `Bool`, `String`, integers, `Float`, `Double`, `Data`, `Date`, `JSON` and `JSONNumber` store the finished value directly, after one type-identity check instead of four dynamic casts. Coding paths are a parent chain, built into an array only when read; index keys are no longer admitted as key text. A number built from Swift's shortest spelling is admitted once, when it is stored. Caller-visible output and error coding paths are unchanged (differential test against Foundation's encoder on 1,500 generated models). A value whose encoding throws and is caught by the caller no longer leaves an unset member behind. Linux, release: Codable encode of 10,000 coordinate pairs 422M -> 236M instructions, 274 KB feed 129M -> 81M.
- `JSONWriter.encode` admits and writes the encoder's own tree directly instead of first materializing a `JSON` value and its object indexes. Bytes are identical for every writing option (differential test), and under any single tight ceiling the direct path succeeds whenever the materializing path does. Linux, release: Codable encode of 10,000 coordinate pairs 38 ms -> 17 ms, 274 KB feed 10 ms -> 5.8 ms.
- **Breaking output change:** the normalized number spelling (`JSONNumberTextStyle.normalized`, the writer default, `numericText()`, previews, CLI output and Codable encoding) is plain decimal notation with the ECMAScript layout: `0.1`, `100`, `2.5`, `-12000`; an exponent only beyond 21 integer digits or below 10^-6 (`1e+22`, `1.5e-7`). 1.x wrote `1e-1`, `1e2`, `25e-1`, `-12e3`. Values, equality, preserved lexemes and canonical RFC 8785 output are unchanged; for a Double's shortest digits the new spelling equals the RFC 8785 spelling. `writesPlainConstructedIntegers` no longer changes any output (#165).
- Native Codable coders treat `Decimal` as a JSON number and `URL` as its absolute string, as Foundation's JSON coders do; 1.x encoded both through their structural Codable forms and could not decode them from Foundation output (#165). A NaN `Decimal` fails encoding.
- Decode Codable scalars without a child decoder: typed and generic `decode` calls for `Bool`, `String`, integers, `Float` and `Double` read the member directly after one type-identity check. Decoder coding paths are a parent chain, built only for errors and `codingPath` reads. Values and error coding paths match Foundation's decoder (differential test on 1,500 generated, partly mutated models); where Foundation reports an unrepresentable number with an empty path, ours names the field. Linux, release: Codable decode of 10,000 coordinate pairs 309M -> 237M instructions.
- `JSONParser.decode` parses into a flat tape instead of `JSON` values: one entry array in document order, strings without escapes kept as input byte ranges until a model reads them, numbers with at most 19 significant digits kept inline, and each object's duplicate check done on decoded key bytes. Short number tokens are checked and charged in one pass. Grammar, failure codes and offsets, and every grammar, text, number, index and retained-byte ceiling match value parsing (differential test on 12,000 generated documents, including wide objects and duplicate keys); only work totals differ. Decoding from `JSON` values lays the value out as a tape first. Linux, release: Codable decode of 10,000 coordinate pairs 237M -> 174M instructions, 274 KB feed 102M -> 74M.
- Encode `Double` without text: its shortest round-trip digits come straight from the bits (Schubfach, table generated by `Scripts/generate_shortest_table.py`), identical to Swift's `description` digits on 300,000 tested values; the two-digit subnormal edge keeps the text path. Encoded doubles are constructed numbers without a lexeme, so `.preserved` writes them in the normalized spelling. The writer lays out inline numbers without a digit array, and encoder trees skip dynamic exclusivity checks like the coding state. Linux, release: Codable encode of 10,000 coordinate pairs 228M -> 146M instructions.
- Cut Codable encoding allocations: `JSON` stores numbers, strings and arrays inline (only objects stay boxed), unkeyed containers append in place without a storage object, finished child encoders are reused for the next sibling unless a model kept them (as Foundation does), element paths are built only when read, and object members probe the key index once. `JSONWriter.encode` no longer re-admits the encoder tree it already admitted while encoding; node, text and digit ceilings are charged once per encoded value. Strings are copied as one run and scanned for escapes in the copy; number digits are produced eight at a time. Linux, release: 10,000 coordinate pairs encode 11.6 ms -> 8.7 ms (2 instead of 10 allocations per pair, Foundation 4.5), 274 KB feed 5.4 ms -> 4.0 ms.
- Faster Codable decoding: the buffer parser scans runs of ASCII and complete, valid multi-byte UTF-8 sequences in one loop and charges them as one run; duplicate-key checks compare stored key hashes before bytes; keyed containers search members from the one after the last match and compare key bytes directly; integer conversion of inline numbers multiplies once and charges its units in bulk (the digit loop remains for overflow and nearly exhausted quotas). Linux, release, 274 KB feed: Codable decode 72M -> 61M instructions, parse 50M -> 42M.
- Encode arrays of `Double`, `Float`, `Int`, `Int64`, `String` and `Bool` as one finished array value, without a container, child encoders or per-element dispatch (Foundation's `JSONEncoder` has the same shortcut). Depth, item, node and text ceilings fail as element-wise encoding does; a nonfinite element still reports its index in the coding path. Admission and the buffer writer handle scalar elements in place, and small-object key lookups charge their comparisons in bulk. Codable containers now count as nodes in `JSONWriter.encode` as they do in `JSONValueEncoder`. Linux, release: encode 10,000 coordinate pairs 98M -> 72M instructions (5.4 ms, Foundation 5.4 ms), 274 KB feed 44M -> 38M (3.4 ms, Foundation 2.9 ms).
- Codable decoding near Foundation's cost: the buffer parser lexes and accepts each token in one step (no token value built and destroyed per token); key entries on the tape keep a 32-bit key hash, so a keyed lookup rejects other members without comparing bytes, and keys are hashed and compared over their contiguous UTF-8 storage; objects past 16 members get a flat open-addressing index, built on the first lookup the member hint misses, and the tape's duplicate check uses the same kind of table instead of a dictionary of arrays; short number tokens are scanned once by the parser and the number reader together; keyed and unkeyed containers decode `Int8`, `Int16`, `UInt`, `UInt8`, `UInt16` and `UInt32` without a child decoder; a container call checks state and cancellation once instead of up to three times; the string-dictionary key check casts only object values. Values, errors and coding paths match Foundation's decoder (new differential test with shuffled, absent and colliding keys). Linux, release, instructions per decode (Foundation `JSONDecoder` in brackets): twitter 141M -> 86M (71M), citm_catalog 294M -> 235M (231M), canada 661M -> 495M (432M).
- Direct model decoding ([ADR 0005](Documentation/Decisions/0005-direct-model-coding.md)): `JSONDecodable` types decode straight from the input through `JSONReader`, without `Decoder` containers, coding-key strings or a tape. Code generated by `@JSONCodable` ([Swift-JSON-Macros](https://github.com/ThorFuchs/Swift-JSON-Macros)) or hand-written conformances read members through a static `JSONFieldTable`. The reader shares the buffer parser's lexer and ceilings; accepted inputs, failures and coding paths match the Codable path (differential test on valid, invalid and 1,500 mutated inputs and a sweep of every grammar and text ceiling). Unknown members are skipped unless `JSONCodingOptions.unknownMembers` is `.reject`. `JSONParser.decode` takes the direct path for `JSONDecodable` types. Standard library scalars, `Optional`, `Array`, string-keyed `Dictionary`, `JSON`, `JSONNumber`, `Date` and `Data` (with the configured strategies), `URL` and `Decimal` conform; a `Decodable`-only field type is read through the Codable decoder for that value. Linux, release, instructions per decode (Foundation `JSONDecoder` in brackets): twitter 40M (71M), citm_catalog 89M (231M), canada 220M (432M).
- Direct model encoding: `JSONEncodable` types write straight to bytes through `JSONEmitter` (field names pre-quoted in the `JSONFieldTable`), without `Encoder` containers or a value tree. Bytes equal `JSONWriter.encode` of the Codable model for every writing option, including sorted keys and indentation (differential test on 300 generated models and all strategies); under any single tight ceiling the emitter succeeds whenever Codable encoding does and still enforces each one. `JSONWriter.encode` takes the direct path for `JSONEncodable` types; library scalars, collections, `JSON`, `JSONNumber`, `Date`, `Data`, `URL` and `Decimal` conform, and `Encodable`-only field types go through the Codable encoder. Linux, release, instructions per encode (Foundation `JSONEncoder` in brackets): twitter 18M (56M), citm_catalog 39M (177M), canada 183M (537M).
- JSONC opt-in input dialect (#140): comments and trailing commas when parsing with the JSONC syntax; strict JSON stays the default.
- Faster modules (W6). HTML rendering appends, escapes and highlights byte runs instead of single bytes: syntax spans come from classifying the buffer writer's output, plain text and prefixes are copied whole, and the protected-character check skips the Unicode property lookup for common blocks (an exhaustive test holds it to the full rule). JSON Schema evaluation steps the active frame in place instead of copying it per step, and each compiled node lists its applicable assertions, so evaluation no longer reclassifies schema keys by name; meta-schema evaluation during compilation uses the work meter's fast path. RFC 8785 canonical output goes through the buffer writer (differential test against the cursor). JSONPath result locations, inspection paths and exact text comparison charge runs instead of bytes, falling back to byte-wise charges near a ceiling so failures are unchanged. Reported `workUnits` shrink accordingly; verdicts, outputs and failures are unchanged. Linux, release, instructions per operation on a 54 KB feed: render 774M -> 138M, schema compile ~300M -> ~145M, validate 66M -> 35M, canonical write 43M -> 10M, `$..handle` 27M -> 14M, structural snapshot 31M -> 25M, structural difference 12M -> 10M. New module workloads in `Tools/ComparativeBenchmarks`.
- Eight bytes at a time (W7, SWAR). The buffer parser skips plain ASCII string runs and indentation spaces in 8-byte words, number tokens take eight digits per step (Lemire), and the buffer writer finds the first byte to escape a word at a time. Loads stay inside one encapsulated `@safe` helper; differential tests hold every scan to its byte-wise rule. Linux, release, instructions per operation: parse citm_catalog 161M -> 153M, direct decode citm_catalog 97M -> 89M, canada 230M -> 225M; outputs, charges and failures unchanged.

## 1.13.0 — Public content digest and Apple platform floors (2026-12-16)

- Add `JSONSHA256` (bounded, streaming, `~Copyable`) and `JSONSHA256Digest` to `JSON` (admission H01). Budgets accumulate across updates in the `core` domain; cancellation is checked inside the loop. Content digest only, no security claims.
- Declare tvOS 18, watchOS 11 and visionOS 2 next to macOS 15 and iOS 18 (requested by Swift-Liquid 4.0, WP0). The `platform-floor` lane cross-compiles every library and the floor consumer for the device (watchOS as arm64_32) and simulator of each non-macOS platform. Compile-time evidence only; nothing runs on those systems in CI.
- Share one streaming SHA-256 core between the public API, `JSONEnvelope`, schema builtins and example determinism. Existing digests are byte-for-byte unchanged.
- Add `JSONHTMLPreviewModel` to JSONHTML: the structured layout's preview classification (sRGB colors, admitted PNG/JPEG rasters, inline formatting and mini-math as typed trees) without HTML, in value preorder, for native viewers such as SwiftUI apps. It runs the renderer's own preview pipeline with the same options, hints, policy and one finite invocation budget, so HTML and native views agree. Rendering output is unchanged. See [the design note](Documentation/Architecture/PreviewModel.md).

## 1.12.1 — Consumer integration and diagnostic hardening (2026-12-12)

- Locate malformed number tokens in document parsing and downstream diagnostics (#138); standalone number parsing and resource policies are unchanged.
- Finish pending scalar tokens at EOF in whitespace-separated streams; do not silently discard the final value or a truncated token.
- Document explicit finite numeric-work tuning and add a separate reproducible numeric workload calibration tool (#139). Default limits and accounting weights are unchanged.

## 1.12.0 — Developer Experience & API consolidation (2026-12-11)

- Organize existing capabilities in a task-oriented Developer Guide with 24 runnable examples and progressive disclosure.
- Add eleven additive codec, document, schema, query and Patch conveniences, preserving existing entry points.
- Add explicit typed location/Pointer interoperability and bounded structured error projections; keep specialized errors authoritative.
- Add bounded complete Transform/NDJSON/root-array collection, two rendering policy factories and a distinct RFC 9535 `jsonpath` CLI.
- Repair validation-before-initialization ownership in the private work meter, preserving cancellation and limits precedence.
- Qualify cumulative source and API identity, complete tests, public consumers and supported platforms before admission.

See [release notes](Documentation/ReleaseNotes/1.12.0.md), [historical qualification gates](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.md) and the [publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.1Publication.md).

## 1.11.0 — queries and diagnostics (2026-12-10)

- Add the opt-in JSONPath library: bounded RFC 9535 query compilation,
  immutable Sendable plans, ordered exact matches and normalized paths.
  Preserve duplicate occurrences, scalar-distinct keys and null versus
  absence. Implement the five standard functions and checked I-Regexp
  matching/searching using the existing private regex runtime.
- Add opt-in `JSONSchemaValidator.validateDetailed` and
  `validateDetailedWithReport` with immutable `JSONDetailedValidationResult`.
  Capture actual occurrences and dynamic reference targets in one evaluation;
  materialize condensed hierarchical output under independent finite limits.
  Preserve Flag/Basic signatures, the existing output enum and explicit
  diagnostic completeness. Correct Basic output-byte reporting.
- Add `JSONWritingOptions.writesPlainConstructedIntegers`: opt-in bounded
  plain decimal spelling for constructed integers in preserved-number mode.
  Original parsed lexemes, normalized spelling and defaults are unchanged.
- Consolidate source, Native and Linux qualification lanes without relaxing
  protected gates; correct JSONPath optimized symbol-graph verification and
  explicitly control stdin in CLI limits report probes.
- Prepare CLI version `1.11.0` and regenerate its deterministic source
  identity. See [release notes](Documentation/ReleaseNotes/1.11.0.md) and
  [qualification checklist](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.11.md).
  The pinned developer kit remains on its validated published version
  until a separate exact-tag qualification refresh.

## 1.10.0 — exact interchange (2026-11-26)

Published as [Swift-JSON 1.10.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.10.0); see the
[publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.10Publication.md).

- Report CLI source version `1.10.0` with a regenerated deterministic source
  identity. See the [minor release notes](Documentation/ReleaseNotes/1.10.0.md)
  and the [1.10 qualification record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.10.md).
- Add `JSONCanonicalWriter`, which writes RFC 8785 JSON Canonicalization Scheme
  (JCS) bytes: compact output, keys ordered by UTF-16 code units, short string
  escapes and ECMAScript spelling of binary64 numbers. Equal values produce equal
  bytes for hashing, signing and content addressing. `NumberPolicy.preserving`
  (the default) refuses a number whose binary64 spelling would denote a different
  exact decimal; `.rounding` rounds to the nearest binary64 value as RFC 8785 does.
  Tests cover the RFC's Appendix B number vectors, its sample document and its
  key-sorting example. The writer does not hash or sign. The existing writer and
  its scalar key order are unchanged.
- Add `JSONPatch.difference(from:to:options:)` and `differenceWithReport`, which
  compute RFC 6902 operations that turn one exact value into another. Equal values
  (exact decimals, scalar keys, order-independent objects) produce no operation;
  objects diff by key, arrays keep their equal prefix and suffix and compare the
  rest by position, other changes are replaced. The result is deterministic and
  applies to the source to give the target, but is not minimal and never uses
  `move`, `copy` or `test`. One cumulative patch ledger covers both inputs and
  the produced operations.
- Add `JSONHTMLRenderer.renderDifference(from:to:)` and
  `renderDifferenceWithReport`, a static, script-free page that shows two exact
  values as one combined tree. Added, removed and changed values carry
  text markers as well as color; equal values stay visible but collapsed. A
  summary, a change list linked by JSON Pointer, a CSS-only "Show changes only"
  toggle and native downloads of the RFC 6902 patch, the source and the target
  complete the page. Its CSP authorizes the two stylesheets by hash and sets
  `script-src 'none'`. The comparison is a package walker in JSON shared with
  `JSONPatch.difference`, so JSONHTML still depends on JSON only.
- Add RFC 7464 JSON text sequences (`application/json-seq`) to JSONStreaming.
  `JSONTextSequence` reads texts framed by the record separator byte with the
  same pull model and budgets as NDJSON. Unterminated top-level scalars are
  treated as possibly truncated (RFC 7464 section 2.4). Malformed texts fail by
  default; `JSONTextSequenceOptions.MalformedTexts.skip` skips them and counts
  them on the iterator, but never skips resource failures. `JSONTextSequenceWriter`
  writes RS, strict JSON and LF per value, as one sequence or in awaited chunks.
- Add `JSONEnvelope`, a versioned record of one payload in RFC 8785 canonical
  bytes. Format version 1 is a canonical object with `digest`, `format`
  (`swift-json-envelope`), `formatVersion` (1), `payload`, `type` and `version`.
  The digest is the SHA-256 of the payload's canonical bytes; decoding checks the
  marker, fields and digest and reports `JSONEnvelopeFailure` for invalid or
  damaged envelopes. The schema-version API uses `Int64` on every platform,
  with the same wire range 1 through 2^53 − 1.
  Equal envelopes encode to equal bytes, and equal payloads
  have equal digests for content addressing. Tests pin bytes and digests computed
  independently.

### Maintenance collected as 1.9.1 hygiene (not published separately)

- Add the `platform-floor` native CI lane. It checks the macOS 15 / iOS 18
  manifest minimums, cross-compiles all twelve libraries for iOS 18 devices and
  the iOS simulator, and builds and runs `Tools/PlatformFloorConsumer`, an
  external consumer declaring the same minimums. Runtime tests on macOS 15-26 or
  iOS 18 systems remain outside CI.
- The CLI source identity no longer covers DocC catalogs (`*.docc`), so
  documentation-only edits no longer require regenerating it.
- Repository housekeeping: superseded remote branches removed; branches without a
  PR were first preserved as `archive/<branch>` tags.
- Developer kit 0.2.0: the skill and its compiled recipes now target published
  1.9.0 (twelve libraries, the CLI, macOS 15 / iOS 18). The repository is a
  Claude Code plugin marketplace (`/plugin marketplace add ThorFuchs/Swift-JSON`),
  and the kit validator checks content and runs in the `docs` lane. The kit
  download release remains a separate maintainer action.

## 1.9.0 — prepared source; publication separate

- Report CLI source version `1.9.0` with a regenerated deterministic source
  identity. See the [minor release notes](Documentation/ReleaseNotes/1.9.0.md)
  and the [1.9 qualification record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.9.md).

- Add exact versioned Transform source definitions, a bounded native codec and
  successful compilation reports through the existing compiler.
- Add finite indexed selection scopes over explicit populations, owner-bound
  positions and private-constructor EOF/accounting witnesses. Admission, projection,
  VM evaluation, provider/output handling and completion share one ledger.
  Preserve order/repeats, first failures and terminal lease accounting; ordinary
  Transform/CLI semantics and all thirteen products remain unchanged.

- Extend public acceptance across schema validation, store/transform reads and
  checked Patch rebuilds, with exact numeric/scalar identity and lifecycle cases.
- Add a frozen capacity/owned-counter matrix and compiled cross-product recipes;
  distinguish diagnostic refusals from completed cells and logical retention from
  timing, RSS and allocations. Library APIs/algorithms and default policies unchanged.

- Add ordered typed-path, snapshot-ordinal and store-position value batches using
  one cumulative native ledger per batch, complete source admission and atomic results.
- Promote the original checked configured-store profile/construction inside
  JSONInspection; add exact-ID lookup and finite complete BFS reference following.
- Preserve exact numbers/scalar identity, unforgeable source-local positions,
  explicit absent/null/link states and original construction error precedence.
- Add external SwiftPM examples, ordinary compiler refusals, boundary/lifecycle/
  concurrency tests and exact scoped CI discovery. Qualification remains source-bound;
  no 1.9 release or performance/platform pass is implied.

- Refine the new store API before release. `JSONStoreFailure` reports a typed
  `JSONStoreFailurePhase` and `JSONStoreCapacity` (raw values keep the original
  phase numbers and capacity names) and is `Equatable`.
  `JSONStoreReferences.strict(marker:)` drops the `validateTargets` flag that only
  accepted `true`; targets are always validated. Add
  `JSONConfiguredStore.collectionIndex(named:)`.
- Add integer record IDs. Each collection declares a `JSONStoreIDKind`; `.string`
  stays the default. Integer IDs compare by exact mathematical value (`7`, `7.0`
  and `7e0` are one ID), stay exact beyond Double precision and never expand large
  exponents. IDs never convert between kinds. `JSONStoreRecordMetadata.id` is now a
  typed `JSONStoreRecordID`, and `lookup(collection:id:)` accepts one; the
  `String` overload remains. String-ID accounting and all 69 pinned NAV12 vectors
  are unchanged.
- Add `JSONInspectionBatch.optionalValues(at:maximumRequests:)`: nil for an absent
  member or an index past the end, the same errors as `values(at:)` otherwise.
- Add `JSONTransformProgram.selectIndices(in:bindings:limits:source:)`, returning
  the selected ordinals with completion statistics identical to the manual loop.
- Move the WASI lane pin to Swift 6.4.2 (`swift-6.4.2-RELEASE_wasm`).

- Composition accounting: apply `inputBytes` per document while keeping reported
  input cumulative, and charge completion's own report (424 logical bytes, 50
  work units) on the original ledger. Add the checked
  `reserveExternalLogicalBytes(_:count:overhead:)` overload; the two-argument form
  is unchanged. Salvaged from the historical composition branch (PR #63) without
  its performance toolkit.

- Lower the Apple deployment minimums from macOS/iOS 27 to macOS 15 and iOS 18.
  Development still uses Swift 6.4 with the macOS 27 SDK. Linux and WASI are unchanged.
- JSONHTML: the WebKit `WebPage` PDF backend is available on macOS/iOS 26 and later;
  earlier systems report the existing `JSONPDFFailure.backendUnavailable`, as on
  platforms without WebKit. The Markdown transfer type uses the system-declared
  `net.daringfireball.markdown` identifier before macOS/iOS 27.
- The platform change alone changes no public API, behavior or dependency on macOS/iOS 27.

## 1.8.0 — prepared source; publication separate

- Add `JSONLocatedTopLevelArraySequence` and `JSONLocatedTopLevelArrayEvent` to
  JSONStreaming. Each root-array element also reports its `JSONSourceSpan`:
  zero-based half-open UTF-8 byte offsets in the complete stream, excluding
  whitespace and separators, independent of chunk boundaries. Spans stay
  provisional until `documentCompleted`; no original bytes are retained.
- Both root-array facades share one strict grammar and pull driver, so quotas,
  errors, statistics and completion are identical. `JSONTopLevelArraySequence`
  behavior and all existing products, dependencies and platforms are unchanged.
- Report CLI source version `1.8.0` with a regenerated deterministic source
  identity. The proposed bounded structural workflows move to 1.9.0 in the
  [roadmap](Documentation/ReleaseRoadmap.md). See the
  [minor release notes](Documentation/ReleaseNotes/1.8.0.md).

## 1.7.1 — prepared source; publication separate

- Fix packaged Draft 2020-12 resource discovery when SwiftPM's native test host
  loads JSONSchema from an XCTest bundle. Search beside that bundle after the
  existing locations; preserve integrity checks, finite cumulative compilation
  budgets, cancellation and selected-resource failure behavior.
- Add a real public native SwiftPM test-host regression in Debug and Release,
  retaining the standalone intact, missing and corrupt resource probes.
- Report CLI source version `1.7.1` with a regenerated deterministic source
  identity. No public API, product, dependency or deployment change is introduced.
- See the [patch release notes](Documentation/ReleaseNotes/1.7.1.md) for scope and
  the source-bound qualification asset attached to the draft release for outcomes.

## Publication note — 28 October 2026

Version 1.7.0 was published from 8557badef562cf2f059e964c113d4a7f60ecbe6c.
The preparation records below retain their original historical wording.

## 1.7.0 — prepared source; publication separate

- Reconcile admitted set/matrix APIs with the reviewed public directed graph,
  shared JSONTransform compiler/pull VM and optional exact value/schema DSLs.
- Retain package-only configured-store preparation/construction with one original
  scope/ledger; no public store, follow or persistence API is introduced.
- Keep twelve libraries plus CLI and thirteen DocC catalogs including the shared
  JSONDSLCore reference. Root dependencies and Apple deployment floors remain unchanged.
- Preserve finite exact semantics and all predecessor fixtures, failures and
  performance/platform holds. Require fresh combined-source qualification; a merge
  is development integration and does not publish a version.
- Prepare the combined source with CLI version1.7.0 and a regenerated deterministic
  source digest. Record exact final-source outcomes in the
  [release checklist](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.7Preparation.md) and
  [release notes](Documentation/ReleaseNotes/1.7.0.md).
- Preserve [consolidation qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Consolidation2026.md)
  and every historical failed attempt; neither preparation nor CI creates a release.

### Historical JTX10 release-candidate checkpoint (unpublished)


- Add opt-in JSONTransform over the existing shared compiler and pull VM; retain
  immutable Sendable plans, guarded invocation-owned execution, exact native output
  admission and package-only cumulative CLI adapters. No second interpreter.
- Include admitted Inspection array evidence, source-attached snapshots, trees and
  sparse tables: ten libraries plus CLI, ten catalogs, 1,214 authored declarations.
- Report candidate source version 1.7.0 with deterministic CLI identity; stable
  remains 1.6.1. Publication and exact-version consumption are separate later gates.
- Preserve loaded-host timing limits, original 8M refusal and separately approved
  private 100k16M profile. Record the explicit one-time allocation-instrumentation
  waiver; events, allocated bytes and profiler overhead remain unknown.
- See [candidate qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.7.0.md) for
  source-bound gates, Apple/Linux/scoped WASI claims and historical holds.

### Historical authored-DSL prototype checkpoint (unpublished)

The value/schema DSL proposal was developed against the earlier 1.4-era source,
but JSONValueDSL and JSONSchemaDSL are absent from the published 1.4.0, 1.5.0 and
1.6.1 manifests. Their first combined public-product preparation is this 1.7 source.
The prototype introduced trusted authored values/schema documents with native exact
semantics and finite iterative finalization; staging/callbacks remain caller work.

### Historical JSONTransform extraction checkpoints

- Add an optional public compiler/pull API over the single existing private query kernel.
- Preserve CLI ownership through package-only cumulative adapters; add real-engine
  lifecycle, exactness, provider and typed failure tests and a standalone consumer.
- Retain rejected inout substitution and Swift 6.4 borrowed-capture compiler failure
  evidence; the guarded handle API and release qualification remain provisional.

### Earlier 1.7 development metadata checkpoint (historical)

- Retain admitted opt-in JSONInspection: observation-only array evidence, exact
  first-seen columns and explicit complete/prefix coverage; 44 authored
  declarations, with all 56 Navigation declarations unchanged.
- Identify development source as `1.7.0-dev`, separate from the eight-library
  1.6 maintenance line. No N3/P1, DSL, accounting or deployment change is implied.

## 1.6.1

- Publish the eight-library maintenance source with matching source, DocC and
  qualification assets; see [1.6.1 qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.6.1.md).
- Run the existing full Native/Linux matrices automatically on release/1.6
  pushes and document bounded build-incident handling; main retains its Pages guard.

- Reconcile published Navigation, eight-library/eight-catalog authority and
  historical candidate records without changing the public API or runtime.
- Report the maintenance source version `1.6.1` with a regenerated deterministic
  CLI source identity. Preserve Swift 6.4/language 6, Apple OS/SDK 27+, Linux/WASI
  scope, empty dependencies, upstream notices and all 49 finite policies.
- Clarify stable versus development documentation and branch-specific release
  inventories. Version headings describe source; official release metadata
  determines publication status.

## 1.6.0 — 2026-10-16

- Add opt-in JSONSchemaExamples: deterministic exact candidates, conservative typed
  construction, offline immutable preparation, versioned provenance and completed
  native root validation before returning a value. Unsupported/exhausted search
  remains explicit and does not establish unsatisfiability.
- Add opt-in JSONNavigation: exact many-node DFS, physical/virtual scopes, finite
  metadata, overlap/stop/pruning policy and explicit completion coverage. Core
  one-node reads remain unchanged; deeper N2 inspection stays deferred.
- Include bounded native composition with shared cumulative work and terminal
  failure accounting. Synthetic capacity qualification keeps five completed imports
  separate from three operational refusals; arbitrary capacity is not promised.

- Add structured JSONHTML layouts with finite string, color, declared raster, inline
  and atomic MathML previews; preserve exact source, complete export/print and shared
  CLI policy. Native, browser and WASI evidence is recorded with remaining assistive
  and host qualification boundaries.
- Preserve the 1.5.1 maintenance repairs. CLI metadata reports `1.6.0` with a
  deterministic source digest. Keep nine products, no root dependencies and all
  49 baseline finite policies.
- Restore native DocC guide navigators at existing URLs, with byte-identical
  per-catalog indexes and twelve focused regression cases. Retain documented
  cross-catalog routing and one observed lazy-chunk loading limitation.

## 1.5.1 — 2026-10-15

- Restore best-effort schema diagnostic omission without latching terminal failure;
  strict diagnostic, work, retention, annotation and cancellation errors still throw.
- Restore all 126 test functions from the separately published 1.2.1 maintenance
  line, public integration/resource consumers and exact discovery/safety inventories.
- Qualify extracted archives without requiring or borrowing a parent Git checkout.
- Replace stale CLI development metadata with an explicit version and reproducible
  source digest; preserve empty dependencies, all seven products and 49 core caps.
- Reconcile README, support/platform guidance, release history and DocC navigation.
  Structured HTML previews remain outside the separate 1.5.1 patch candidate.

## 1.5.0 — 2026-10-15

- Ship the bounded swift-json CLI: strict formatting/validation, Pointer, staged
  Patch, exact pull queries/arithmetic, advanced filters, streaming and HTML/text/
  Markdown rendering. Add offline strict Responses schema fragment helpers.
- Preserve the six libraries and add only the executable; no root dependencies.
- Qualify native and ARM64/x86_64 Linux behavior/safety, source reproduction,
  public consumers and six DocC catalogues. Full CLI/WASI and Apple model helpers
  remain unqualified/unavailable. Frozen CLI metadata reports 1.4.0-dev/unknown,
  explicitly disclosed in the release notes and repaired in the next candidate.

## 1.4.0 tag — 2026-10-15

The protected public version tag exists; its separate GitHub release remains draft.
These additive APIs are also included in the published 1.5.0 release.

- Add E2's shallow JSON parsing, checked object construction, decimal-text and
  pre-parsed Pointer entry points; exact-key membership and three-state presence
  composition; and direct validation from an immutable compiled schema plan.

- Add the opt-in JSONBridges product with trusted integer construction, checked
  integer projection, explicitly named Double round-trip-text admission and
  policy-explicit Double/Foundation Decimal projection. Core imports remain
  isolated. The generic JSON.number integer overload is deferred because it
  changes existing literal overload resolution. Exact-binary source conversion,
  Float-family and Decimal source bridges remain deferred.

## 1.3.0 — 2026-10-14

- Add typed caller diagnostics and coherent JSONDocument byte-span rendering to
  JSONHTML, with exact target identity, explicitly missing-parent attachment and
  finite cumulative annotation/path/message accounting. Rendering never asserts
  schema validity or archives source bytes; replaced roots invent no locations.

- Add explicit main-actor PDF preparation from immutable static HTML, with genuine
  A4/Letter text-range pagination, an explicit continuous mode, cumulative finite
  accounting, cancellation/deadline lifecycle and prepared-byte-only transfer.

- Add opt-in styled RTF to immutable JSONHTML prepared exports. An owned bounded
  strict-token emitter preserves pretty JSON text, Unicode scalar sequences and
  number spellings; native decoding checks font, colors and actual tab positions.
  Finite style/UTF-16 ceilings complement cumulative work/output/retention limits.
  Direct JSON defaults remain JSON, HTML, plain text and Markdown.

- Add immutable prepared JSON, UTF-8 text, Markdown and expanded static HTML in
  JSONHTML, plus Apple native JSON Transferable conformance with strict import.
  Preparation preserves exact lexemes/scalars/order under one cumulative meter;
  selected-format closure guards prevent transport from exposing hidden artifacts.
  Real receiving-app/device qualification remains separate.

- Add opt-in JSONHTML interactive disclosure, container outline, literal search,
  native-byte JSON/Pointer copy and downloads, and complete print content; qualify
  three browser engines separately from Safari/device/accessibility release gates.

- Develop JSONHTML as the fifth product for 1.3: exact formatted standalone HTML,
  shared strict-writer token formatting, literal tab indentation, cumulative
  finite reports, bounded script-free output and a fifth native DocC catalogue.

## 1.2.1 — 2026-10-14

Published from the separate 1.2 maintenance branch. Add 126 behavior/conformance
functions, public integration and missing/corrupt-resource acceptance, complete
coverage export and explicit performance disposition. Repair best-effort schema
diagnostics and Git-free qualification identity. These two repairs and the added
suites were absent from 1.3.0 through 1.5.0; the 1.5.1 candidate restores them.
Historical qualification and performance receipts retain their original scope.

## 1.2.0 — 2026-10-13

- Add Swift 6.4 Ubuntu 24.04/glibc ARM64/x86_64 builds and portable schema integrity.

- Add local full-language wasm32 WASI support, preserving all four products and
  the empty root dependency graph. Twelve cumulative UInt64 quotas can exceed
  Int.max without changing profiles; allocation capacities retain Int guards.
  Check retired work overflow before admission. Load integrity-pinned schema
  resources beside the WASI command and throw structured missing-resource errors.
  Add exact portable qualification with explicit host/safety scope.

## 1.1.1 — 2026-10-13

- Keep object-schema construction and document admission within one cumulative
  budget, including live retention and terminal owned failures/cancellation.
  Tight limits that previously fit each phase separately can now fail the composed
  call. Public signatures and finite default profiles are unchanged.

- Update release documentation for the published 1.1.0 package and its macOS,
  iOS and iPadOS 27 baseline.

## 1.1.0 — 2026-10-12

- Scoped typed reads with cumulative reports, native model projection and guarded
  cursor invalidation; explicit numeric fidelity and absent/null presence.
- Native JSON value-coding conveniences and immutable exact Version 1 payload.
- Metered adaptive exact-key metadata and incremental duplicate recognition;
  ordered members and exact collision confirmation remain authoritative.
- macOS/iOS 27 deployment minima and corrected schema bundle layout; public
  SDK/simulator and disk-backed SwiftData consumers. Full physical-device
  qualification follows the approved 1.1 matrix: physical iPhone required, iPad
  SDK/simulator acceptance with physical iPad deferred.
- Correct native ISO-8601 calendar fields and strict Base64 unused padding bits.
  See API migration guidance; no limits/profile weights or dependencies raised.
- Release failed Base64 scratch from logical retention while preserving consumed
  work and terminal operational errors. Add 19 acceptance/conformance tests,
  public mobile recovery checks and a focused debug/release/ASAN QA lane.


## 1.0.0 — 2026-10-11

First stable release.

- Public GitHub Pages documentation with four native DocC references; the exact
  artifact publishes from `main` after native, safety and documentation CI pass.
- Public README with eight executed Swift examples; complete authored API/parameter
  documentation, focused DocC guides and verified native-symbol DocC catalogs.

- Four SwiftPM library products on Swift 6.4, Swift 6 and macOS 27: JSON,
  JSONSchema, JSONStreaming and JSONPatch. No root package dependencies.
- Exact bounded decimal mathematics and decoded-scalar key/text identity;
  ordered objects with order-independent equality and hashing.
- One strict incremental UTF-8 parser and writer; native value-based Codable,
  presence/construction helpers, RFC 6901 Pointer, owned source documents,
  bounded previews/diagnostics and versioned operation reports.
- Draft 2020-12 compilation/evaluation with explicit immutable registries,
  packaged meta-schema bootstrap, vocabularies, static/dynamic references,
  successful-branch annotations, unevaluated behavior, native formats,
  flag/basic output and raw declaration inspection.
- Private interruptible, budgeted ECMA-262 2020 Unicode regex implementation;
  pinned Unicode 13 tables and plan-local immutable program sharing.
- Staged RFC 6902 and RFC 7396, including root removal and intermediate limits.
- Pull event/value streams, strict NDJSON, root-array provisional elements and
  explicit completion, awaited sinks, backpressure and cumulative quotas.
- Pinned independent syntax/schema suites with enumerated policy outcomes,
  deterministic malformed replay, native concurrency/safety lanes, public
  qualification and benchmark tools, compiled examples and four DocC catalogs.

Qualification details and counts are in Documentation/Qualification/README.md. Resource
policy bounds logical work/ownership; it is not an operating-system RSS ceiling.
E09 keeps scalar scanning and no retained scratch pool. SIMD and regex prefilters
remain unselected; projection and RFC 7464 framing remain deferred.

### Exact coding and public reports

- Reject lossy native String-dictionary and changed CodingKey spelling projections.
- Add exact JSONObject Codable round-trips and a raw-schema compile report that
  includes document admission within the same cumulative meter.
- Make native cancellation qualification rendezvous after counted work, without
  timing sleeps; retain an invocation-local package-only checkpoint observer.
- Qualify twenty frozen explicitly rooted downstream schema vectors and public
  cumulative budgets in a separate consumer; no protocol/runtime dependency added.
