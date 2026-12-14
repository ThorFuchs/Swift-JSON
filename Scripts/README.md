# Development tools

Python 3 standard-library tools, run from the repository root. Tool packages are
separate from the dependency-free library. Native lanes fail on unsupported hosts.

| Command | Purpose |
| --- | --- |
| `python3 Scripts/public_check.py` | Public inventory, links, baseline and finite profiles |
| `python3 Scripts/preflight.py` | Actual native OS/compiler/SDK receipt |
| `python3 Scripts/ci.py --lane native` | Manifests, builds, Swift Testing, consumers and suites |
| `python3 Scripts/ci.py --lane platform-floor` | Manifest minimums macOS 15 / iOS 18 / tvOS 18 / watchOS 11 / visionOS 2, every library and an external consumer at those minimums cross-compiled for the device (watchOS arm64_32) and simulator of each non-macOS platform, and the consumer run on macOS (Debug/Release) |
| `python3 Scripts/ci.py --lane safety` | Address/Thread Sanitizer and strict memory safety |
| `python3 Scripts/ci.py --lane navigation` | N1 product exact discovery, Debug/Release, strict-memory and real external SwiftPM consumer/compiler/DocC proof; no release action |
| `python3 Scripts/ci.py --lane linux` | Actual Linux preflight, portable products, exact root/cap/corpus/consumer counts and source reproduction |
| `python3 Scripts/ci.py --lane linux-safety` | Linux Address/Thread Sanitizer and strict memory safety |
| `python3 Scripts/ci.py --lane wasm` | Matched Swift 6.4 WASI debug/release, exact root/corpus/cap/consumer counts, two-host public parity and structured resource failures |
| `python3 Scripts/qualify_linux_reproduction.py --output PATH` | Actual source archive, byte-equal rebuild, clean extraction, build/tests and public consumer |
| `python3 Scripts/ci.py --lane docs` | Fourteen DocC catalogs, authored API/parameter coverage, synchronized executable guide/README examples and verified static Pages site |
| `python3 -B Scripts/developer_guide.py` | Check exact task registry, standalone sources, SwiftPM manifest and synchronized guide fences (no Swift execution) |
| `python3 -B Scripts/developer_guide.py --write` | Explicitly regenerate guide artifacts after editing reviewed tasks and sources |
| `python3 -B Scripts/qualify_developer_guide.py --output PATH` | Native Debug/Release execution of every guide; output directory must be new |
| `python3 Scripts/ci.py --lane source-preflight` | Exact public source inventory, generated CLI identity, qualification and event harnesses |
| `python3 Scripts/ci.py --lane apple` | Automatic macOS CI: build with tests, focused export tests, structured Apple PDF tests and Apple export consumer, CLI ownership, R0 ownership/reader probes, MobileQualification and the public consumer |
| `python3 Scripts/ci.py --lane archive-pr` | Git-free independent consumer reproduction; not the full release archive gate |
| `python3 Scripts/ci.py --lane archive` | Git-free full native reproduction and byte-equal source archives; required for release admission |
| `python3 Scripts/ci.py --lane schema-examples` | G1 focused native tests, exact optional-product graph and actual public consumer/access-control probes |
| `python3 Scripts/ci.py --lane schema-examples-safety` | G1 Release ASan, shared-generator TSan and strict memory-safety compilation; supplements full safety |
| `python3 Scripts/build_documentation_site.py` | Transform already-qualified DocC archives and verify static routes/assets |
| `python3 Scripts/qualification_watchdog.py --timeout 900 --output PATH -- COMMAND` | Process-group timeout and native receipt |
| `python3 Scripts/archive_candidate.py --output PATH` | Public source archive with exact hashes and byte-equal rebuild |

Fixture import and Unicode/schema generators retain pinned input hashes and
licenses. They neither publish nor introduce runtime network resolution.
Receipts go to `.build/ci/` and GitHub Actions artifacts. Private local records
and original frozen archives stay in ignored `Artifacts/`.

`Scripts/qualify_ergonomics.py` is part of native/Linux CI: eight real-module
compiler probes and three synchronized, executed public guide fences.

`schema_example_documentation.py` synchronizes all ten S3 DocC Swift blocks with
their public consumer. `verify_schema_example_documentation.py` rejects count/import/
drift and receipt mutations; the native/docs qualifiers execute the ten blocks in
two actual processes. Root README fences execute in the external consumer; its actual manifest
controls the selected products. The three 1.11 entry-point examples are also
kept byte-identical with their DocC fences.
The maintenance repair restores `--lane coverage` / `--lane linux-coverage` as
explicit profiling tools, `--lane linux-qa` and `--lane wasm-qa` as scoped execution
lanes. Their receipts retain precise scopes; preparation does not establish a pass.
`Scripts/generate_cli_identity.py --check` rejects stale CLI source metadata.
`Documentation/Qualification/TestDiscovery.json` is the reviewed exact root, QA,
shared-state and portable inventory; it does not infer expected counts from the
current test output. Native and Linux retain all 49 public cap outcomes.

NAV8 adds `qualify_public_projections.py`: independent public SwiftPM Debug/
Release/ASan16 checks,18 full-codegen negatives and3 executable guide blocks.
`qualify_projections.py` retains private sparse-storage/reducer/invariant proofs.
Both run through native/Linux and focused Inspection; all49 caps/126 maintenance
identities and exact root/cardinality checks remain required.
