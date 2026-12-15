# Command-line workflows

The `swift-json` executable, introduced in 1.5.0, accompanies thirteen libraries in published 1.12.1. It uses the
same exact decimal/scalar model, strict grammar, explicit offline schema resources
and finite cumulative limits. It has no network provider, shell filter or universal
jq compatibility claim.

Build the selected release or source checkout with Swift 6.4+:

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
| 1 | Completed invalidity, provider incompatibility or query false/null with `-e` |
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

Offline `schema provider openai-format|openai-tool` commands check frozen local
profiles and construct request fragments. They make no API request or remote
acceptance guarantee. Apple model/schema helpers and full CLI/WASI execution remain
outside the qualified CLI scope. Apple/Linux acceptance receipts identify actual
source, compiler and architecture; library WASI results are a separate boundary.

## Version and source identity

Development main and a versioned release candidate are distinct sources. Read
`--version` and `--version --json` from the selected checkout. Published stable
1.12.1 reports `1.12.1` with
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

Generate with `python3 Scripts/generate_cli_identity.py`; CI runs `--check` and
rejects stale output. Generation and the executable need no Git checkout, network,
timestamp or environment-derived version. Public subprocess acceptance runs both
version forms from an owned temporary directory outside the checkout.

The [CLI reference](Architecture/Release1.4/CLIReference.md),
[filter dialect](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/QueryCore.md),
[arithmetic](Architecture/Release1.4/Arithmetic.md),
[advanced filters](Architecture/Release1.4/Advanced.md) and
[provider contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Providers.md) define exact semantics.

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
