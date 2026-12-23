# Building and maintaining the DocC catalogs

Swift source comments are the API documentation authority. Native compiler symbol
graphs supply declarations and links for fourteen 1.11 development DocC catalogs:
thirteen library references plus the shared non-product JSONDSLCore reference.
Product catalogs combine the reference with curated Topics and usage guides.
Stable 1.6.1 assets retain their separate eight-catalog scope. See the
[Swift DocC documentation](https://www.swift.org/documentation/docc/).

## Build locally

Use macOS/SDK 27+, Swift compiler/tools 6.4+ and Swift language mode 6. Select the
supported Xcode through `DEVELOPER_DIR` if it is not the system default. If the
standalone compiler defaults to a different SDK than SwiftPM, set `SDKROOT` to
the supported path reported by `xcrun --sdk macosx --show-sdk-path`; keep the
selected SDK consistent across compilation and probes. DocC comes
with that toolchain; the Python scripts use only their standard library. No extra
documentation engine or root-package dependency is required.

```sh
python3 Scripts/ci.py --lane docs
```

The lane records native preflight, extracts fresh public symbol graphs, requires
summaries and named-parameter documentation on every authored public declaration,
checks README Swift fences against their executable consumer source, runs that
consumer, and compiles all fourteen catalogs with warnings as errors. Missing
symbols/comments, stale examples or a failed catalog fail the lane. Every
authored guide is also checked in the compiled archive for a direct curated
module topic and a navigation hierarchy. The three new 1.11 README fences
(JSONPath, Detailed diagnostics and plain integer writing) must match their
DocC source fences byte for byte before the consumer executes.

For the DX-A wave, the lane additionally checks the exact 24-task Developer Guide
registry, all generated Swift fences and the 13 directly curated new articles. It
builds and runs 24 distinct public executable targets in Debug and Release (48
required markers), verifies the semantic API graph against the published 1.11
baseline, and retains per-command logs under `.build/handoff/docc/developer-guide/`.
Only documentation text, declaration positions and compiler-generator spelling
are omitted from that graph comparison. Any admitted DX-B additions require a
reviewed update of the stage-specific graph guard. The original guide, coverage,
README, safety and route checks remain mandatory.

The lane also executes the standalone schema-examples consumer (15 preserved cases and two
expected compiler rejections), plus every Swift block in the five original JSONSchemaExamples
guides (ten independently scoped snippets, executed in two processes). Every successful consumer value, including the
offline-reference case, receives an independent native verdict and strict
roundtrip check. Remaining work is derived from public limits and cumulative
statistics; the consumer imports no private meters.

| Output | Purpose |
| --- | --- |
| `.build/handoff/docc/JSON.doccarchive` | JSON API and exact values/native coding guide |
| `.build/handoff/docc/JSONSchema.doccarchive` | Schema API and offline validation guide |
| `.build/handoff/docc/JSONSchemaExamples.doccarchive` | Certified candidates, conservative construction, deterministic provenance and finite lifecycle |
| `.build/handoff/docc/JSONStreaming.doccarchive` | Streaming API and completion/backpressure guide |
| `.build/handoff/docc/JSONRendering.doccarchive` | Exact formatted HTML API and rendering guide |
| `.build/handoff/docc/JSONPatch.doccarchive` | Patch API and choosing/applying patches guide |
| `.build/handoff/docc/JSONBridges.doccarchive` | Opt-in native numeric conversion and fidelity guide |
| `.build/handoff/docc/JSONInspection.doccarchive` | Opt-in exact structural traversal and coverage |
| `.build/handoff/docc/JSONPath.doccarchive` | Released RFC 9535 immutable query API and bounded query guide |
| `.build/handoff/docc/JSONInspection.doccarchive` | Observed array evidence and row coverage |
| `.build/handoff/docc/JSONTransform.doccarchive` | Exact compiled plans, guarded pull scopes, finite reports and typed failures |
| `.build/handoff/docc/JSONValueDSL.doccarchive` | Trusted value authoring API and guide |
| `.build/handoff/docc/JSONSchemaDSL.doccarchive` | Trusted schema authoring API and guide |
| `.build/handoff/docc/JSONDSLCore.doccarchive` | Shared structural reference; no standalone product |
| `.build/handoff/docc/symbols/` | Public compiler symbol graphs grouped by module |
| `.build/handoff/docc/coverage.json` | Counts and documentation-coverage failures |
| `.build/handoff/docc/receipt.json` | Commands, toolchain, counts, exits and diagnostics |
| `.build/handoff/docc/compiled-catalogs.tar.gz` | All fourteen development catalogs with exact native filenames |
| `.build/handoff/docc/compiled-catalogs.MANIFEST.sha256` | Hashes for every archived catalog file |
| `.build/handoff/pages/site/` | Candidate site of this checkout: landing page, gallery, Developer Guide and all fourteen references |
| `.build/handoff/pages/receipt.json` | Transformations, input/output hashes and route/asset verification |

Open a `.doccarchive` in Xcode for the compiled reference. To preview a source
catalog in a local browser after the lane has produced its symbol graphs:

```sh
xcrun docc preview Sources/JSON/Documentation.docc \
  --additional-symbol-graph-dir .build/handoff/docc/symbols/JSON \
  --fallback-bundle-identifier org.swift-json.JSON \
  --port 8770
```

Use the URL printed by DocC. Substitute another product's catalog, graph directory
and bundle identifier to preview it. Generated output is ignored and uploaded as
Native CI artifacts, with 30-day hosted retention. Source catalogs and build scripts
are versioned. [GitHub Pages](https://thorfuchs.github.io/Swift-JSON/) serves the
references of the latest stable release, built the same way from its tag.

CI transports the compiled catalogs in a tar archive because native DocC filenames
can contain colons, which GitHub's artifact uploader rejects as individual files.
On the supported Mac, extract `compiled-catalogs.tar.gz` into an empty directory
with `tar -xzf compiled-catalogs.tar.gz`, then open the desired `.doccarchive` in Xcode.
The manifest and receipt preserve file-level and archive-level digests.

## Publish and preview the website

[The website](https://thorfuchs.github.io/Swift-JSON/) documents the latest stable
release, not `main`. The docs lane builds two sites with the same scripts:

| Site | Documents | Output | CI artifact |
| --- | --- | --- | --- |
| Stable | The tag of the latest stable GitHub release | `.build/handoff/pages/stable/site/` | `github-pages`; published from `main` |
| Candidate | The checked-out source, with a preview banner | `.build/handoff/pages/site/` | `documentation-candidate-preview`; never published |

The channel, version and commit on the landing page, the bar above every DocC page,
the source links and `build-info.json` must agree, or the build fails. For the stable
site, `source_commit` is the tag's commit and `tooling_commit` is the checkout that
built it: the page design (`Documentation/Site/`), the gallery (`Examples/Gallery/`)
and the scripts. The candidate site is always `"channel": "development"`.

### Build and look at the site locally

This works on the supported Mac and, as an unqualified preview, on Linux with a
Swift 6.4 toolchain. Fetch the tags first.

```sh
python3 -B Scripts/documentation_release.py \
  --output .build/handoff/pages/latest-release.json \
  --commit-output .build/handoff/pages/latest-release-commit.json
python3 -B Scripts/build_documentation_release.py \
  --metadata .build/handoff/pages/latest-release.json \
  --commit .build/handoff/pages/latest-release-commit.json
python3 -B Scripts/serve_documentation.py
```

Open `http://localhost:8771/Swift-JSON/`. For the checked-out source instead:

```sh
python3 -B Scripts/build_documentation_release.py --candidate --output .build/handoff/pages/candidate
python3 -B Scripts/serve_documentation.py .build/handoff/pages/candidate/site
```

A Linux build has no pages for declarations that exist only on Apple platforms. Its
receipt says so with a `blocked` environment, and the publish job refuses it. To look at a CI
artifact, extract its `artifact.tar` into an empty folder and pass that folder to
`serve_documentation.py`.

### What the build does

1. `documentation_release.py` reads GitHub's
   [latest release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release)
   and the commit of its tag. Drafts and prereleases are rejected. Both answers are
   kept as build inputs; a failed request fails the build.
2. `build_documentation_release.py` extracts that commit with `git archive`, after
   comparing it with the local tag. It compiles every catalog with warnings as errors
   and links each declaration to its source line.
3. `documentation_gallery.py` builds the gallery programs and `swift-json` against the
   same source, runs them and compares every output with `Examples/Gallery/Expected/`.
4. `build_documentation_site.py` assembles the site: DocC's native
   `transform-for-static-hosting` under `/Swift-JSON/<module>`, the DocC bar and colors,
   the landing page, the developer guide from the source's own task registry, and the
   sitemap. `documentation_pages.py` fills the templates; an unknown placeholder, a
   missing route, a module without a navigation entry in `site.json` or a result that no
   program printed is an error.

### Change the site

- Text and layout: `Documentation/Site/index.html` and `site.css`. Module descriptions
  and groups: `site.json`. The guide list of each module comes from its DocC index.
- Examples: see [Examples/Gallery](../Examples/Gallery/README.md). They must compile
  against the latest stable release.
- Addresses: `Documentation/Site/routes.txt` lists the published pages that must stay.
  When one moves, record `old/ -> new/` there and the build writes a redirect.

### Publish

The publish job runs only on `main`, after all native, safety and docs jobs succeed,
and deploys the `github-pages` artifact of that run. Just before the deployment it asks
GitHub again and stops if the release is a draft, a prerelease or superseded, or if the
tag names another commit. A stopped or failed run leaves the deployed site online.
Only that job receives `pages: write` and `id-token: write`; the `github-pages`
environment restricts deployments to `main`. Pull requests build both sites and cannot
deploy.

A merge does not cancel a running `main` build. It waits for that build, and GitHub keeps
only the newest waiting run, so several merges in a row lead to one more build.

A new release does not start a build by itself, because a release event runs on a tag
and the environment accepts only `main`. Run Native CI on `main` after publishing a
release ([RELEASING.md](../RELEASING.md)). See
[ADR 0012](Decisions/0012-stable-documentation-site.md) for the reasons and the
remaining limits.

### Navigation indexes and browser checks

Authored guide URLs retain `/documentation/documentation/<guide>/`. The native
DocC client requests `index/documentation/index.json` on those pages, while its
static export supplies `index/index.json`. The site builder copies each catalog's
native index byte for byte to that additional path. It preserves existing guide,
symbol and asset URLs and does not modify DocC's JavaScript. Qualification rejects
missing, stale or foreign-catalog indexes, missing indexed routes and guides absent
from the index. The Pages receipt records both index paths, their shared digest and
the covered guides for each product. Focused regression fixtures run inside the
native docs lane; run them separately with `python3 -B Scripts/test_documentation_site.py`.

Browser acceptance must also open a guide directly, confirm the sidebar has links
without a fetching error, follow a sidebar symbol link and return to a guide.
Repeat direct guide navigation for all catalogs and the five schema-example
guides. A successful article render or static HTML-link check alone does not prove
that the client fetched its navigator index.

## Write useful API comments

Use native Swift `///` comments: a concrete summary, semantics that affect callers,
named parameters, return meaning and relevant throws behavior. Explain admission,
limits, exactness, missing/null distinctions, provisional completion and ownership
at the API where they matter. Do not copy a function name into a placeholder summary.
Use checked DocC symbol links for related API and curate guides under Topics.
Document protocol conveniences honestly when they are unmetered.

Coverage includes authored public types, members, enum cases and methods added to
external types. Compiler-synthesized members and extension container nodes are
excluded: they have no independent authored declaration to document. Complete
coverage establishes presence and parameter coverage; semantic review and native
examples are still required for accuracy. The private regex target is excluded.

## Keep examples and evidence reproducible

README installation snippets are manifest fragments. The following Swift fences
are compiled in `Examples/Consumer/Sources/Consumer/READMEExamples.swift`, in order.
The array helper is also exercised with the consumer's one-byte chunk source. After
editing a fence, regenerate that source with `documentation_catalog.readme_examples`
and review the change; the docs lane rejects drift.

Run native and safety lanes when code changes; required branch checks also run on
public documentation PRs. Preserve published source/evidence identities and create
a distinct successor archive when source content changes. Performance evidence is
reused only when its measured implementation and workload remain applicable.

### Keep schema example guides executable

Every Swift fence in `Sources/JSONSchemaExamples/Documentation.docc/*.md` is counted,
hashed and synchronized with the separate public consumer. The current contract is
ten snippets across five guides, covering exact values/keys, offline definition
selection, deterministic replay, format/default policy, remaining work and explicit
search failure. The docs/native consumer qualifiers require both process completions
and preserve all original 15 consumer cases and two compiler negatives.

```sh
python3 -B Scripts/schema_example_documentation.py --write
python3 -B Scripts/verify_schema_example_documentation.py
swift run --package-path Examples/SchemaExamplesConsumer SchemaExamplesConsumer --documentation
```

Review the generated DocumentationExamples.swift diff after editing a guide. Missing,
extra, empty or foreign-import snippets and source drift fail qualification. The
`#sourceLocation` directives map compiler errors to the authored guide. The root
README has fifteen executable Swift fences in its separate eight-library consumer;
installation fragments remain manifest examples, checked by real package manifests.
Native DocC checks symbol links and the site verifies the new limits-guide route.
