# Comparative benchmarks

Swift-JSON against [Foundation](https://github.com/swiftlang/swift-foundation)
`JSONEncoder`/`JSONDecoder`/`JSONSerialization` (Vapor's default content coder),
[swift-yyjson](https://github.com/mattt/swift-yyjson) and
[IkigaJSON](https://github.com/orlandos-nl/IkigaJSON), measured with
[ordo-one/benchmark](https://github.com/ordo-one/benchmark), the harness Vapor
uses for its own benchmarks. This separate package keeps Swift-JSON's root
dependencies empty. Competitor versions are pinned exactly.

## Workloads

Names follow `<operation>.<fixture>.<library>`.

| Fixture | Shape |
| --- | --- |
| `item` | Vapor's `content.*` benchmark model: id, name, price, three tags |
| `items100` | 100 of those, as in Vapor's `decode-JSON-array-of-100` |
| `feed500` | REST-style feed: 500 posts, nested authors, optionals, non-ASCII text (~200 KB) |
| `geo10k` | 10,000 coordinate pairs, number-heavy (~400 KB) |

Operations: `encode` (Codable to bytes), `decode` (bytes to Codable model) and
`parse` (bytes to each library's own untyped tree). The `direct` library is
Swift-JSON's direct model path (`JSONDecodable`/`JSONEncodable`): the same models
with conformances in the shape `@JSONCodable` generates, written by hand in
`DirectConformances.swift` so this package needs no swift-syntax build. The
`swiftjson` column stays the Codable path. Fixtures are generated
deterministically; no third-party corpus is redistributed.

Module workloads run for Swift-JSON alone on a 100-post feed (~54 KB), because
no competitor offers the same operations with the same guarantees:
`render` (interactive HTML), `schemaCompile` and `validate` (JSON Schema 2020-12),
`canonical` (RFC 8785), `jsonpath` (`$..handle`), `patch` (50 replace operations),
`diff` (structural difference to a 99-post feed) and `snapshot` (structural
inspection records). Names are `<operation>.feed100.swiftjson`.

Before timing, every library must round-trip the fixture exactly. A library that
fails is reported as `EXCLUDED` and not measured. IkigaJSON 2.5.4 is excluded
from `decode.geo10k` because it returns neighbouring doubles (for example
`-99.54542000000001` for `-99.54542`).

Swift-JSON runs with the `.offline` resource profile, because the default
`.balanced` profile rejects `geo10k` (numeric work budget). Budget accounting
stays enabled.

## Running

From the repository root, on Linux or macOS with Swift 6.4:

```sh
# Allocation counts:
swift package --package-path Tools/ComparativeBenchmarks --allow-writing-to-package-directory \
  benchmark baseline update counts
# Wall clock:
BENCHMARK_MODE=time swift package --package-path Tools/ComparativeBenchmarks \
  --allow-writing-to-package-directory benchmark baseline update time
# Cross-library table (p50, ratio to Swift-JSON):
python3 Tools/ComparativeBenchmarks/compare.py \
  Tools/ComparativeBenchmarks/.benchmarkBaselines/JSONBenchmarks/time/results.json
```

`BENCHMARK_MODE=smoke` runs each benchmark once. Use `--filter 'decode\..*'` to
select benchmarks.

For paired Codable diagnostics, `BENCHMARK_MODE=profile-memory` measures gross
requested allocation bytes (`mallocBytesCount` on Swift 6.4's interposer) and
sampled changes in resident memory (`peakMemoryResidentDelta`).
`BENCHMARK_MODE=profile-time` measures wall clock separately. Both add a
`profileUnkeyed1000` model with 1,000 arbitrary unkeyed child callbacks, so the
profile covers boxes without keyed members as well as the usual four fixtures.
These modes are experimental and never used by the count gate.

## CI

`.github/workflows/benchmarks.yml` runs on Linux only. For pull requests that
touch `Sources/JSON`, it measures malloc counts for the PR and its base and fails
on a regression beyond 2% at p90; an improvement passes and is reported. Malloc counts are deterministic on shared
runners. Wall-clock time is measured on `main` and on manual runs; it is
informative only. Each run writes the comparison tables to the job summary.

During PR #262's storage qualification only, an additional diagnostic step
runs after the unchanged allocation gate, including on an allocation failure.
It uses one runner and the same harness (with the other benchmark sources and
manifest checked for equality) on the PR base, pinned previous inline candidate and
candidate. The original allocation baselines are not overwritten.
`profile_codable.py` reports p50/p90 and sample counts in raw bytes/ns, including
the candidate's Foundation comparison. Missing profile metrics are reported
as failures, not zeroes. Sampled resident memory and shared-runner times are
informative, not a physical memory cap or a final speed claim.

Results describe one host and one toolchain. They are not a published performance
claim. The older `Tools/Benchmarks` runner stays the source for logical-retention
receipts.
