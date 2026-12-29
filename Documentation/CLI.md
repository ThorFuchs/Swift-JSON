# Command-line workflows

The `swift-json` executable, introduced in 1.5.0, accompanies fifteen libraries in 2.2.0. It uses the
same exact decimal/scalar model, strict grammar, explicit offline schema resources
and finite cumulative limits. It has no network provider, shell filter or universal
jq compatibility claim.

From 2.1 on, releases include the program for macOS (Apple silicon) and Linux (arm64,
x86_64); see [Install without Swift](#install-without-swift-21). To build the selected
release or source checkout, use Swift 6.4+:

```sh
swift build -c release --product swift-json
swift run swift-json help
swift run swift-json query --compact '.items[] | select(.active) | .name' input.json
swift run swift-json validate --schema schema.json input.json
swift run swift-json stream check --framing ndjson records.ndjson
swift run swift-json render input.json --output inspection.html
```

`help COMMAND` describes options. Named output uses owned staging and installs only
after complete input/EOF and successful writes; `--overwrite` is explicit. Stdout
can retain an accepted prefix after a later streaming failure. Diagnostics and
optional JSON reports go to stderr; invalidity differs from operational failure.

| Exit | Meaning |
| --- | --- |
| 0 | Completed success |
| 1 | Completed invalidity, differing documents with `diff --check`, provider incompatibility or query false/null with `-e` |
| 2 | Usage/configuration or an explicitly unavailable capability |
| 3 | Query compilation failure |
| 4 | Empty query with `-e`, or explicitly allowed absent Pointer |
| 5 | Strict JSON, uncaught query, Patch or schema operational failure |
| 6 | Resource quota/overflow |
| 7 | IO, broken pipe or no-progress sink |
| 130 | Cancellation or handled SIGINT |

Use `--limits conservative|balanced|offline` and an optional versioned limits file.
Reports retain cumulative work and remaining allowances. Logical retained bytes do
not cap RSS or caller/SDK instructions. Exact division needs an explicit finite
scale and rounding policy when the mathematical result repeats.

Offline `schema provider` commands check frozen local
profiles and construct request fragments. They make no API request or remote
acceptance guarantee. Apple model/schema helpers and full CLI/WASI execution remain
outside the qualified CLI scope. Apple/Linux acceptance receipts identify actual
source, compiler and architecture; library WASI results are a separate boundary.

## Install without Swift (2.1)

Download `swift-json-VERSION-SYSTEM.tar.gz` and its `.sha256` file from the
[release](https://github.com/ThorFuchs/Swift-JSON/releases), where `SYSTEM` is
`macos-arm64`, `linux-arm64` or `linux-x86_64`:

```sh
name=swift-json-2.2.0-linux-x86_64
base=https://github.com/ThorFuchs/Swift-JSON/releases/download/2.2.0
curl -fLO "$base/$name.tar.gz" -O "$base/$name.tar.gz.sha256"
sha256sum -c "$name.tar.gz.sha256"          # macOS: shasum -a 256 -c
mkdir -p ~/.local/opt ~/.local/bin           # any directories you like
tar -xzf "$name.tar.gz" -C ~/.local/opt
ln -s ~/.local/opt/$name/bin/swift-json ~/.local/bin/swift-json
```

- Keep the directory together and link to the program. `validate` and `schema` read the
  official meta-schemas from the files next to it and fail with `metaSchema` without them.
- Linux: the Swift runtime is linked in. The program needs glibc 2.34 or newer and
  `libstdc++`: RHEL 9, Ubuntu 22.04, Debian 12 and later. Alpine (musl) is not supported.
- macOS: macOS 15 or later. The program is signed with a Developer ID and notarized
  by Apple. macOS checks that online when a browser downloaded the archive, so the first
  start then needs a network connection.
- `share/` holds the completion scripts for bash, zsh and fish.
- `gh attestation verify FILE --repo ThorFuchs/Swift-JSON` shows the workflow and commit
  that built a Linux archive. The macOS program is signed after that build; check it with
  `codesign --verify --strict --verbose bin/swift-json`.

`python3 Scripts/package_cli.py` builds the archive for the current machine and
`sh Scripts/test_cli_program.sh ARCHIVE` installs and runs it in an empty directory. See
[ADR 0018](Decisions/0018-prebuilt-cli-programs.md).

## Version and source identity

Development main and a versioned release candidate are distinct sources. Read
`--version` and `--version --json` from the selected checkout. Release
2.2.0 reports `2.2.0` with
a separate generated source identity. The distinct RFC 9535 `jsonpath` command
shipped in 1.12.0; it is absent from the published 1.11.0 tag.
Use `swift-json jsonpath QUERY [INPUT]` for ordered normalized path/value NDJSON
records after complete strict input; Transform `query` remains a separate dialect.
Neither a source version nor passing CI establishes publication.

The [source-line matrix](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/ReleaseLines.md) and
[1.12.1 publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.1Publication.md) distinguish the
published thirteen-library release from earlier source lines.
Historical consolidation and RC records retain their original scope.

The frozen 1.5.0 executable reports `1.4.0-dev` and revision `unknown`; its release
notes disclose that limitation. The 1.5.1 maintenance release corrects it, and
1.6.0 reports `1.6.0`. Both use the same source-identity interface:

```sh
swift run swift-json --version
swift run swift-json --version --json
```

Human output identifies the source version. JSON adds `revisionKind` with value
`source-sha256`; `revision` is `sha256:` plus a lowercase 64-digit digest. This
digest hashes the ordered content manifest for `Package.swift` and every file in
`Sources`, excluding generated `CLIBuildIdentity.swift` and DocC catalogs
(`*.docc`), which are documentation rather than compiled source. The manifest uses
UTF-8 relative paths and SHA-256 file digests. It is a source-content identity,
not a Git commit, binary digest, wall-clock build ID or assertion of publication.

Generate with `python3 Scripts/generate_cli_identity.py`. The committed file is
only kept current in release commits, so pull requests do not conflict on it:
between releases `Scripts/ci.py` regenerates it before recording its source
inputs, and a source checkout of `main` may report the identity of an earlier
source state until you regenerate. Release candidates (tags, `release/*`
branches, dispatched full CI, or `SWIFT_JSON_RELEASE_CANDIDATE=1`) must already
carry the current value; CI rejects them otherwise. Generation and the executable need no Git checkout, network,
timestamp or environment-derived version. Public subprocess acceptance runs both
version forms from an owned temporary directory outside the checkout.

The [CLI reference](Architecture/Release1.4/CLIReference.md),
[filter dialect](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/QueryCore.md),
[arithmetic](Architecture/Release1.4/Arithmetic.md),
[advanced filters](Architecture/Release1.4/Advanced.md) and
[provider contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Providers.md) define exact semantics.

## What this build can do (`capabilities` and `completions`, 2.1)

```sh
swift-json capabilities            # version, commands and features in four lines
swift-json capabilities --json     # everything, for scripts, apps and agents
```

`capabilities --json` writes one version 1 object with these members:

| Member | Content |
| --- | --- |
| `executable` | Version, source identity, platform and architecture, as in `--version --json` |
| `features` | The same names as in `--version --json` |
| `commands` | Name, summary, `forms` (fixed words and operands) and `options` of every command |
| `commonOptions` | Options that every command accepts |
| `exitStatuses` | Status and meaning |
| `limitMetrics` | Metric names that a `--limits-file` accepts, under `cli` and `json` |

An option lists its spelling, `short` and `alias`, what it `takes` (`nothing`, `value`,
`nameAndValue` or `remainingArguments`), the accepted `choices` or bounds and the
`default`. `forms` names the only forms that accept it. Version 1 only gains members.
In-process it is `JSONCommand.capabilities()`.

Completion scripts for commands, options, fixed values and files:

```sh
eval "$(swift-json completions bash)"                       # in ~/.bashrc
swift-json completions zsh > "${fpath[1]}/_swift-json"      # then start a new shell
swift-json completions fish > ~/.config/fish/completions/swift-json.fish
```

The scripts are static text: completing never starts `swift-json`. Write them again after
an update. The argument parser, `help`, `capabilities` and the completions share one
command table ([ADR 0017](Decisions/0017-cli-command-table.md)).

## In scripts, CI jobs and agents

CI runs the program as a script would (`Scripts/qualify_cli_workflows.py`) and holds it to
these rules. The checks read the commands and options from `capabilities --json`, so they
cover new ones too.

- A command that fails on its arguments, or on an input that is missing or malformed from
  the start, writes nothing to standard output. With `--diagnostics=json`, standard error
  is one JSON object with `category` and `code`. The exit status is one of the declared.
- Commands that write record by record keep what they wrote before a later failure. Use
  `--output` to get all or nothing.
- In a pipe, use `set -o pipefail`. Otherwise the shell reports only the last command.
- A reader that closes the pipe early ends the command with status 7, an interrupt with
  130. A file named by `--output` then keeps its old content.

```sh
set -eo pipefail
swift-json schema infer --framing ndjson --strict records.ndjson --output record.schema.json
swift-json validate --schema record.schema.json new-record.json
swift-json diff --check expected.json actual.json
```

The same script compares the results of 14 filters with `jq` where it is installed.

## Commands as a library (JSONCommands, 2.1)

Every command is also available in-process through the `JSONCommands` product,
with the same output bytes, diagnostics, reports and exit statuses:

```swift
import JSONCommands

let result = await JSONCommand.validate(schema: schemaBytes).run(on: documentBytes)
print(result.exitStatus, result.outputText)              // 0 or 1, {"valid":…}
let same = try JSONCommand.parse(arguments: ["format", "--compact"])
print(JSONCommand.jsonPath("$..id").shellCommand(file: "data.json"))
// swift-json jsonpath -- '$..id' data.json
```

The library reads no files: the document is standard input, auxiliary files
come from `JSONCommand.files`, and `--output` results are returned in
`JSONCommandResult.files`. See [ADR 0013](Decisions/0013-cli-commands-library.md).

## Computing, checking and applying patches (`diff` and `patch`, 2.1)

`swift-json diff BEFORE AFTER` writes the RFC 6902 patch that turns `BEFORE` into
`AFTER`; `patch --patch` applies it again. One of the two may be `-` for stdin.

```sh
swift-json diff before.json after.json > changes.json
swift-json patch --patch changes.json before.json   # equal to after.json
swift-json diff --match-key id before.json after.json
swift-json diff --merge before.json after.json > merge.json   # RFC 7396 merge patch
swift-json patch --merge --patch merge.json before.json
swift-json diff --check expected.json actual.json   # exit 1 when they differ
```

- `--match-key KEY` matches array records by a unique string or number member, so a
  reordered record is one `move`. Arrays without that member on every element are
  compared by position, as without the option.
- `--merge` writes a merge patch. A new or changed `null` member in `AFTER` cannot be
  expressed; the command then writes nothing and exits 5 with `unrepresentableNull`.
- `--check` exits 1 when the documents differ and 0 when they are equal; the patch is
  written either way, so a failing CI step shows what changed. Equality is the exact
  model's: `1.0` equals `1` and key order does not count, but text in a different
  Unicode normalization differs. Malformed input still exits 5.
- `patch --merge` applies the patch file as a merge patch. A `null` root patch writes
  `null`; it does not remove the root.
- `--match-key` and `--merge` exclude each other (exit 2). Equal documents give `[]` (or `{}` for
  equal objects with `--merge`), and differences exit 0 without `--check`.

Both inputs, the comparison and the output share one ledger, and `--output` is
installed atomically. In-process they are `JSONCommand.diff(to:as:check:)`,
`JSONCommand.patch(_:)` and `JSONCommand.mergePatch(_:)`.

## Inspecting a document (`inspect`, 2.1)

`inspect shape` reports the rows of one array, `inspect structure` the nodes of a
document or subtree. Both help with an unknown document before writing a query or a
schema.

```sh
swift-json inspect shape --at /items data.json
swift-json inspect shape --at /items --max-rows 100 data.json
swift-json inspect structure --max-depth 2 data.json
```

Each command writes one object. Its first members are `version` (1), `inspection`
(`shape` or `structure`), `at` (the selected JSON Pointer) and `coverage`.

| Command | Member | Meaning |
| --- | --- | --- |
| `shape` | `coverage` | `complete`, `examinedRows`, `totalRows` |
| | `rowKinds` | number of rows per kind |
| | `arrayLengths` | `minimum` and `maximum` length of rows that are arrays, or `null` without any |
| | `columns` | per member name of object rows, in order of first appearance: `name`, `firstRow`, `present`, `missing` (object rows without it), `null`, `kinds` |
| `structure` | `coverage` | `complete`, `examinedNodes`, `unexpandedNodes` (nodes whose children `--max-depth` left out), `stoppedAtMaximum` (`--max-nodes` left out later nodes) |
| | `kinds`, `maximumDepth` | counts and depth of the listed nodes |
| | `nodes` | in document order: `path` (JSON Pointer, usable with `pointer`), `kind`, `depth`, `children` |

- Kinds are `object`, `array`, `string`, `number`, `boolean` and `null`, always all six.
- `--max-rows`, `--max-depth` and `--max-nodes` limit what is examined, from the
  start of the document and never as a random sample. The whole input is still parsed
  and checked. `coverage.complete` is then `false` if something was left out.
- The counts describe this document only. They are not a schema and say nothing
  about other documents.
- `structure` never writes values, only member names (in `path`), kinds and counts.
- `shape` on a value that is not an array exits 5 with `wrongKind`, a Pointer without
  a target with `missingTarget`.

Later 2.x releases may add members to version 1; removing or redefining one raises
`version`. In-process the commands are `JSONCommand.inspectShape(at:maxRows:)` and
`JSONCommand.inspectStructure(at:maxDepth:maxNodes:)`. See
[ADR 0015](Decisions/0015-inspect-reports.md).

## Inferring a schema (`schema infer`, 2.2)

`schema infer` writes a JSON Schema 2020-12 for data that has none. Every record of the
inputs is valid against it.

```sh
swift-json schema infer data.json
swift-json schema infer --formats --strict records.ndjson more.ndjson
swift-json stream array list.json | swift-json schema infer
```

By default a file may hold one document or many records (`--framing values`); each is one
sample. The third form describes the elements of an array instead of the array.

| Option | Effect |
| --- | --- |
| `--strict` | `additionalProperties: false` on every object |
| `--formats` | `format` where every string is a `date-time`, `date`, `uuid`, `uri` (with `://`) or `email` |
| `--enum-limit N` | `enum` for up to N different strings that repeat, at least twice on average |
| `--bounds` | `minimum` and `maximum` from the numbers seen |
| `--examples N` | up to N different strings and numbers per place as `examples` |
| `--tuples N` | `prefixItems` where all arrays have the same length, at most N |
| `--compact`, `--indent`, `--tab` | layout, as for `format` |

- `required` lists the members present in every object at that place. `integer` needs
  numbers written without fraction and exponent; `1.0` gives `number`.
- `--enum-limit`, `--bounds` and `--examples` copy values from the data into the schema.
  Without them it holds only names and kinds.
- The schema describes the data that was read. Check it before you rely on it.
- Without any record the schema accepts everything.

In-process it is `JSONCommand.inferSchema(options:)`, and `JSONSchemaInference` in
JSONSchema. See [ADR 0019](Decisions/0019-schema-inference.md).

## Writing an example for a schema (`schema example`, 2.2)

`schema example` writes a value for a schema, for a test, a request or a form. The value
is written only after the validator accepted it.

```sh
swift-json schema example order.schema.json
swift-json schema example --seed 7 --compact order.schema.json
swift-json schema example --provenance order.schema.json --output example.json
```

| Option | Effect |
| --- | --- |
| `--seed N` | vary the value, 0 through 2^64 - 1. The same version, schema, options and seed give the same value; two seeds may give the same one. Without a seed: small values in a fixed order |
| `--assert-formats` | check known formats, too. Values are constructed for `email` only |
| `--max-attempts N` | give up after validating N candidates, default 16 |
| `--provenance` | write `value`, `valid`, `formatsAsserted` and `provenance` (generator version, seed, attempts, digests) |
| `--resource URI=PATH` | offline schema resource, as for `schema check` |
| `--compact`, `--indent`, `--tab` | layout, as for `format` |

Without a value nothing is written, and the code says why:

| Code | Exit | Meaning |
| --- | --- | --- |
| `schemaExample.unsatisfiable` | 5 | the schema accepts no value at all, such as `false` |
| `schemaExample.unsupportedFeature` | 5 | the generator cannot construct for this schema, for example with `$dynamicRef` |
| `schemaExample.searchExhausted` | 6 | no candidate was valid. This says nothing about whether a valid value exists |
| `limitExceeded` and other resource codes | 6 | the work limits stopped the search |

Optional members are usually left out, and `format` is not checked unless asked, as in
`validate`. In-process it is `JSONCommand.schemaExample(...)`, and
`JSONSchemaExampleGenerator` in JSONSchemaExamples. See
[ADR 0021](Decisions/0021-schema-example-command.md).

## Checking a schema for an AI provider (`schema provider`, more profiles in 2.2)

`schema provider` checks a schema against the documented rules of one provider and writes
the fragment for the request. It makes no request and changes nothing in the schema.

```sh
swift-json schema provider anthropic-format order.schema.json
swift-json schema provider mcp-tool --name create_order order.schema.json
```

| Profile | Writes | Rules read |
| --- | --- | --- |
| `openai-format`, `openai-tool` | Responses `text.format`, one function tool | 2026-10-15 |
| `anthropic-format`, `anthropic-tool` | Messages `output_config.format`, one tool with `strict: true` | 2026-12-26 |
| `gemini-format` | Interactions `response_format` | 2026-12-26 |
| `mcp-tool` | one tool of a `tools/list` result | specification 2026-07-28 |

- `--name` is required, except for `anthropic-format` and `gemini-format`. Their requests
  have no place for a name, so it is refused there.
- Exit 1 comes with a list of issues. `unsupportedKeyword` is refused by the service
  according to its documentation. `unenforcedKeyword` is accepted without effect, such as
  `minLength`. `unverified: true` marks what the documentation does not mention.
- `$schema` is one of those for all profiles but `mcp-tool`. Remove it from an inferred
  schema first: `swift-json query 'del(.["$schema"])' schema.json`.
- Exit 0 is no promise that the service accepts the schema. Size and complexity limits
  are not checked.

See [ADR 0022](Decisions/0022-provider-profiles.md).

## Generating Swift types (`types`, 2.2)

`types` writes one Swift file with `Codable` types. By default it reads data, infers a
schema and generates from that, so the types decode every record it read. With
`--from-schema` the input is a JSON Schema 2020-12.

```sh
swift-json types --root-name User users.ndjson
swift-json types --from-schema --public schema.json --output Models.swift
swift-json stream array list.json | swift-json types --root-name Element
```

| Option | Effect |
| --- | --- |
| `--from-schema` | read one schema instead of data |
| `--root-name NAME` | name of the type for the whole document, default `Root` |
| `--public` | `public` types, structs with a public initializer |
| `--numbers decimal`, `double`, `json-number` | type of numbers with a fraction, default `Decimal`; integers are `Int` |
| `--framing`, `--enum-limit N` | for data, as for `schema infer` |
| `--formats` | for data: `Date`, `UUID` and `URL` where every string allows it. A schema's own formats always count |

- `first_name` becomes `firstName` with a `CodingKeys` entry. Elements of `addresses`
  are an `Address`, nested in the type that uses them. Targets of `$ref` are top-level types.
- Where Swift has no matching type, such as a string or a number, the member is a `JSON`
  value with a comment that says why.
- `Date` needs a coder with the date strategy `.iso8601`.
- `--enum-limit` copies values from the data into the source.

In-process it is `JSONCommand.types(...)` and `JSONCommand.typesFromSchema(options:)`; the
generator is `JSONSwiftGenerator` in JSONCodeGen. See
[ADR 0020](Decisions/0020-swift-type-generation.md).

## JSON and CBOR (`cbor`, 2.3)

`cbor encode` writes one JSON document as CBOR (RFC 8949), `cbor decode` one CBOR item as JSON.

```sh
swift-json cbor encode order.json --output order.cbor
swift-json cbor decode order.cbor
swift-json cbor decode --notation key.cbor      # {1: 2, 3: -7, -2: h'65ed'}
swift-json cbor decode --substitute key.cbor    # {"1": 2, "3": -7, "-2": "Ze0"}
```

| Option | Effect |
| --- | --- |
| `--deterministic` | `encode`: shortest form with sorted keys (section 4.2.1); `decode`: refuse any other form |
| `--numbers exact`, `refusing`, `rounded` | `encode`: for numbers that neither a CBOR integer nor a floating-point value holds, use the tags 2 to 4 (default), fail, or take the nearest floating-point value |
| `--substitute` | `decode`: base64url text for bytes, the content of a tag, digits for integer keys, `null` for `undefined`, NaN and infinities |
| `--notation` | `decode`: diagnostic notation (section 8) instead of JSON |

- `encode` writes the bytes alone, without a line end, also to standard output.
- Without `--substitute`, `decode` fails with exit status 5 and a code such as
  `unrepresentableBytes` for an item that JSON cannot hold.
- Encoding and decoding gives the same values; the spelling of numbers is not kept.

In-process they are `JSONCommand.cborEncode(...)`, `cborDecode(...)` and `cborNotation()`; the
library is JSONCBOR. See [ADR 0026](Decisions/0026-cbor.md).

## Input for other JSON software (2.1)

`format`, `validate` and `stream` accept `--i-json`. It refuses valid JSON outside
RFC 7493 (I-JSON): numbers that change when read as binary64, as JavaScript does, and
Unicode noncharacters such as U+FFFE.

```sh
printf '%s' '{"id":9007199254740993}' | swift-json validate --i-json --diagnostics json
```

The command exits 5 with the code `numberBeyondBinary64` or `noncharacter` and the byte
offset of the value. With `--framing ndjson` the offset counts from the start of the
line. Accepted input is written as without the option. The option applies to the input
documents, not to a schema. In-process it is `JSONCommand.requiringIJSON()`. See
[ADR 0016](Decisions/0016-i-json-profile.md).

## Provisional programmatic transformations

The unpublished 1.7.0 candidate offers an optional public library over the
same compiler and pull VM used by `swift-json query`. It does not change the CLI
flags, framing, input cursor, diagnostics, staged files or exit codes documented
here. Public library users supply exact native values and an explicit optional
provider; the CLI retains process/file ownership and closing-syntax/EOF checks.
See the [public API](Architecture/API.md#provisional-jsontransform-extraction-17-feature-branch)
and [runnable consumer](../Tools/TransformQualification). This product is not in
stable 1.6.1 and this note does not publish 1.7.0.

## RFC 9535 JSONPath (1.12 development candidate)

`jsonpath` selects occurrences from one strict document; it is not an alias for
`query`, whose Transform dialect and behavior remain unchanged.

```sh
printf '%s' '[null,9007199254740993]' | swift-json jsonpath '$[1,0,1]'
```

```json
{"path":"$[1]","value":9007199254740993}
{"path":"$[0]","value":null}
{"path":"$[1]","value":9007199254740993}
```

The query is compiled before opening the input. Evaluation follows strict EOF
validation, and each occurrence is represented by its RFC 9535 normalized path
and original exact value. Empty selection is successful with no output. Repeated
occurrences and nulls are retained. The input defaults to stdin.
`--output PATH` uses the existing atomic staging/installation policy; stdout can
retain a prefix if a later output operation fails. `--overwrite` is explicit.
JSON/CLI work and retention share the original invocation ledger, including query
compile, input parsing, evaluation and serialization. A conservative additional
plan reservation is charged by the existing evaluator. The evaluator bounds
intermediate and final matches before the CLI result-count check and output.
Syntax of the query exits 3; malformed input exits 5; resource refusal exits 6.
Existing diagnostics and `--report=json` apply.

## Contract inventory for 2.0 (CLI00)

Audit of the `swift-json` surface on `main` before 2.0.0 (#159, epic #137),
built from source on Linux x86_64 with Swift 6.4.1. It records what exists, what
2.0 changes underneath it, and which output changes should ship in the major
rather than later.

### Commands

| Command | Input framing | Output | Options that shape output | Library |
| --- | --- | --- | --- | --- |
| `format` | one document, `--i-json` (2.1) | JSON + LF | `--compact`, `--indent`, `--tab`, `--sort-keys`, `--number-style` | JSON |
| `validate` | one document, `--i-json` (2.1) | `{valid,issues,truncated}` | `--schema`, `--resource`, `--max-issues` | JSONSchema |
| `pointer` | one document | JSON + LF, or nothing (exit 4) | `--allow-missing` | JSON |
| `patch` | one document + `--patch` | JSON + LF, or nothing for root removal | `--merge` (2.1) | JSONPatch |
| `diff` (2.1) | two documents | patch + LF, exit 1 for differences with `--check` | `--match-key`, `--merge` | JSONPatch |
| `inspect shape` / `inspect structure` (2.1) | one document | version 1 report + LF | `--at`, `--max-rows` / `--max-depth`, `--max-nodes` | JSONInspection |
| `query` | `values` (default), `document`, `ndjson`, `-n`, `-s`, `-R` | JSON or raw text per result | jq-style output flags, `--number-style` | JSONFilterRuntime (Transform) |
| `jsonpath` | one document | NDJSON `{path,value}` | `--number-style` (2.1) | JSONPath |
| `stream check` | `values`, `document`, `ndjson`, `--i-json` (2.1) | `{completed,inputRecords}` | `--framing` | JSONStreaming |
| `stream cat` / `stream array` | as above / root array | compact JSON + LF per record | `--framing`, `--number-style` (2.1) | JSONStreaming |
| `schema check` | schema file | compile metadata | `--resource` | JSONSchema |
| `schema infer` (2.2) | `values` (default), `document`, `ndjson` | JSON Schema + LF | `--strict`, `--formats`, `--enum-limit`, `--bounds`, `--examples`, `--tuples`, layout options | JSONSchema |
| `schema example` (2.2) | schema file | JSON value + LF | `--seed`, `--assert-formats`, `--max-attempts`, `--provenance`, `--resource`, layout options | JSONSchemaExamples |
| `types` (2.2) | `values` (default), `document`, `ndjson`; one schema with `--from-schema` | Swift source | `--from-schema`, `--root-name`, `--public`, `--numbers`, `--enum-limit`, `--formats` | JSONCodeGen |
| `cbor encode` (2.3) | one document | CBOR bytes | `--deterministic`, `--numbers` | JSONCBOR |
| `cbor decode` (2.3) | one CBOR item | JSON + LF, or diagnostic notation | `--deterministic`, `--substitute`, `--notation`, layout options | JSONCBOR |
| `schema provider openai-format` / `openai-tool` | schema file | request fragment | `--name`, `--description`, `--resource` | JSONSchema |
| `schema provider anthropic-format` / `gemini-format` (2.2) | schema file | request fragment | `--resource` | JSONSchema |
| `schema provider anthropic-tool` / `mcp-tool` (2.2) | schema file | tool definition | `--name`, `--description`, `--resource` | JSONSchema |
| `render` | one document | HTML, text or Markdown | `--format`, `--presentation`, `--theme`, `--layout`, preview options | JSONRendering |

All commands share `--limits`, `--limits-file`, `--output`/`--overwrite`,
`--diagnostics human|json` and `--report none|json`. `--version --json` lists
13 features and the filter dialect `swift-json-filter/1`. Exit codes are the
table above and are unchanged by 2.0.

### Machine-readable contracts

| Contract | Version field | Depends on implementation-defined counters |
| --- | --- | --- |
| Diagnostic (`--diagnostics json`) | `version: 1` | No: category, code, metric, limit, attempted usage, byte offset |
| Report (`--report json`) | `version: 1` | Yes: `totalWorkUnits`, `remainingWorkUnits` and `peakLogicalRetainedBytes`. Record, result and byte counts and all resolved limits are stable |
| Version (`--version --json`) | none | No |
| Limits file | `version: 1` | Limits keep their meaning; the work cost behind a limit changes |
| `inspect` reports | `version: 1` | No |
| `validate` and `stream check` results | none | No |

In 2.0 the work counters change with every optimization (decision D3). The report
keeps its fields and `version: 1`; its documentation must say that work and
retention figures are implementation-defined and comparable only within one
build. No CLI test or consumer may pin exact work figures.

### Number notation differs between commands

Exact values are always preserved, but the spelling of numbers is not consistent.
For the input `[2.50, 0.1, 1E3, 100]`:

| Command | Output |
| --- | --- |
| `format` (default `--number-style preserved`), `query '.'`, `pointer`, `render` | `2.50`, `0.1`, `1E3`, `100` |
| `format --number-style normalized` | `2.5`, `0.1`, `1000`, `100` |
| `jsonpath`, `stream cat`, `stream array` (default `--number-style normalized`) | `2.5`, `0.1`, `1000`, `100` |
| the same with `--number-style preserved` (2.1) | `2.50`, `0.1`, `1E3`, `100` |
| `query` arithmetic results such as `.[0] + 0` | `2.5` |

Before 2.0 the normalized spelling always used an exponent (`1e2` for `100`).
The defaults of `jsonpath` and `stream` stay as they are in 2.x, so existing
pipelines keep their output.

### Recommendations

1. **Done:** `jsonpath`, `stream cat` and `stream array` have the shared
   `--number-style` option since 2.1 (#203), with the default `normalized` unchanged.
   The `normalized` spelling becomes plain decimal notation in 2.0
   (maintainer decision, 16 December 2026), following the JavaScript rule: no
   exponent up to 21 digits, otherwise `1e+22` or `1e-7`. `canonical` and
   `preserved` stay unchanged. Computed `query` results follow it.
2. **In 2.0 (documentation only):** mark report work and retention figures as
   implementation-defined; keep `version: 1`.
3. **In 2.0 (with #140):** `--jsonc` on input commands, output stays strict JSON.
4. **Done in 2.1 (CLI01, #160):** `capabilities --json` and the `features` list are
   generated from the parser's command table, so they cannot drift.
5. **2.1, CLI02 (#161):** `diff` over `JSONPatch.difference` (done with #167 and
   #204), `diff --check` and `patch --merge` for RFC 7396 (done).
6. **Candidates without an issue:** `canonicalize` (RFC 8785 JCS, in the library
   since 1.10) and `digest` (`JSONSHA256`, since 1.13), and RFC 7464 `json-seq`
   framing for `stream` and `query`. All three exist in the libraries and need
   only thin adapters.
7. **Comparisons with jq, gojq, jaq, jd and gron** belong to CLI05 (#164), measured
   on the same host; this audit makes no speed or safety ranking.
