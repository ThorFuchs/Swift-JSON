# Development tools

Python 3 standard-library tools, run from the repository root. Tool packages are
separate from the dependency-free library. Native lanes fail on unsupported hosts.

## CI lanes

`Scripts/ci.py --lane NAME` runs one lane and writes receipts to `.build/ci/NAME/`.
GitHub Actions runs every lane below except `wasm`.

| Lane | Where | What it runs |
| --- | --- | --- |
| `source-preflight` | Linux and macOS, every PR | Public inventory, CLI identity, harness and event-reader tests, HTML asset mirror |
| `apple` | macOS, every PR | Apple toolchain manifest, build, root tests and Apple-only probes |
| `docs` | macOS, PRs that touch docs inputs; main | DocC catalogs, API comment coverage, executable guide and README examples, stable and candidate website |
| `linux`, `linux-safety`, `composition` | Linux x86_64 and arm64, every PR | Portable build, tests and consumers; sanitizers; composition scale |
| `native`, `safety`, `archive`/`archive-pr`, `platform-floor` | macOS, main, release branches and dispatch | Full native qualification, sanitizers, Git-free reproduction, deployment minimums |
| `wasm` | manual | Swift WASI SDK build and tests under Node and WasmKit ([WebAssembly](../Documentation/Architecture/WebAssembly.md)) |

`Scripts/native_lanes.py` selects the macOS lanes per event.

## Test inventory

`Scripts/test_inventory.py` reads every `@Test` function in `Tests/*Tests` (and in
a tool package's `Tests/`), evaluating `#if` blocks per platform. CI requires a
`swift test` run to execute exactly that inventory, or for a filtered run every
matching function, so adding or renaming a test needs no count update. An unknown
`#if` condition is an error; add it to `PLATFORMS` in that script.

```sh
python3 -B Scripts/test_inventory.py --platform linux    # counts per test module
python3 -B Scripts/test_inventory.py --names             # every function
```

## Other tools

| Command | Purpose |
| --- | --- |
| `python3 Scripts/public_check.py` | Public inventory, links, baseline and finite profiles |
| `python3 Scripts/preflight.py` | Actual native OS/compiler/SDK receipt |
| `python3 -B Scripts/developer_guide.py [--write]` | Check or regenerate the executable developer guide |
| `python3 -B Scripts/qualify_developer_guide.py --output PATH` | Native Debug/Release execution of every guide |
| `python3 Scripts/verify_html_assets.py [--write]` | Check or regenerate the JSONRendering asset mirror and CSP hashes |
| `python3 -B Scripts/build_documentation_release.py` | Documentation site of the latest stable release, or of this checkout with `--candidate` ([guide](../Documentation/DocumentationTooling.md#publish-and-preview-the-website)) |
| `python3 -B Scripts/documentation_gallery.py --output PATH [--write]` | Run the website's examples and compare or accept their output |
| `python3 -B Scripts/serve_documentation.py [SITE]` | Serve a built site under `/Swift-JSON/`, as GitHub Pages does |
| `python3 Scripts/build_documentation_site.py` | Assemble and verify the candidate site from qualified DocC archives (docs lane) |
| `python3 Scripts/qualification_watchdog.py --timeout 900 --output PATH -- COMMAND` | Process-group timeout and native receipt |
| `python3 Scripts/archive_candidate.py --output PATH` | Public source archive with exact hashes and byte-equal rebuild |
| `python3 Scripts/qualify_linux_reproduction.py --output PATH` | Source archive, byte-equal rebuild, clean extraction, build/tests and consumer |

The `generate_*.py` and `import_fixtures.py` scripts regenerate Unicode, number and
schema tables and import external fixtures from pinned inputs with recorded
hashes and licenses. They are not run in CI and never resolve anything at runtime.

Receipts go to `.build/ci/` and GitHub Actions artifacts. Private local records
and original frozen archives stay in ignored `Artifacts/`.
