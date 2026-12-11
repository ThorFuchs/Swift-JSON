# DX-B01–B06: additive API consolidation — R0 candidate

Status: implemented locally; design and API admission, supported compilation,
execution and protected integration remain pending. Roadmap: issue #133.
Exact implementation parent: `87977bccdde1a6742e5f4acd4fef71ae00a8708e`,
tree `d62c4da7240a4141650befcb35345b789d0f6bd9` (PR #135 DX00 + DX-A).
The immutable 1.11.0 tag, release assets, kit source pin and platform floors are
unchanged. No release publication is authorized by this document.

## Architecture decisions

The four proposed overloads are revised to distinct names: `parseTextWithReport`,
`parseDataWithReport`, `compileRaw`, `applyingDocumentWithReport`. A Swift 6
compiler model shows that adding overloads to an existing unique basename makes
an untyped method reference ambiguous. The distinct names preserve that pattern;
real external consumers explicitly exercise the previous inferred method types.
The model is not a compiler witness for the actual Swift-JSON API. Final naming
and release admission require review. The eleven candidate declarations,
including exact defaults, source owners and type identities, are specified in
[DXBAdditions.json](DXBAdditions.json). The original proposals remain in the
[design register](DesignRegister.json).

| Sprint | Candidate implementation | Authority and accounting |
| --- | --- | --- |
| B01 | String/Data parse reports; mapped Data document report | One parsing meter; shared old copy/admission path, strict byte grammar, same label precedence and coherent spans. No extra parse or representation conversion. |
| B02 | String writer report | Same writer, UTF-8 bytes and charged owned String result. Existing plain path does not materialize statistics. |
| B03 | Raw schema compiler; three compiled-schema validation facades | Raw document admission and compile share one ledger; forward once through the existing validator; explicit Detailed selection; no default policy or diagnostic semantic change. |
| B04 | Compiled JSONPath evaluation and report | Forward once through configured evaluator, preserving plan readmission, typed locations, duplicate occurrences and finite query budget. |
| B05 | Present-document patch report | Wrap input as `.document(value)` and delegate once; `.removed` and `.document(.null)` stay distinct. |
| B06 | Cross-product integration | Preserve original signatures, resource profiles, test population and DX-A executable source bindings. Add independent consumers and exact additive graph guard. |

No new engine, dependency, capacity metric, global cache, implicit lossy
conversion or platform floor. Plain String/Data parser, mapped-document and
String writer share private implementations without an extra statistics
materialization. Existing failures propagate without a successful report.

## Qualification contract

- Four new root test files, exactly 16 functions (5 core, 5 schema, 3 query, 3
  patch); exact names pinned in `TestDiscovery.json`. Four shared tests exercise
  pre-cancellation and independent concurrent reuse. Existing inner-operation
  active cancellation tests remain mandatory; the new wrappers do not claim new
  instrumented in-flight cancellation evidence.
- Representation parity, exact numbers and Unicode, mapped spans, offline
  registry, diagnostic policies and materialized output, typed duplicate matches,
  null/removed root identity, failures and inclusive N/N-1 limits are asserted.
- Four separate external executable targets, two configurations, eight exact
  runtime markers. Two builds plus eight runs; source hashes before/after.
  These are candidate path-dependency consumers, not a published 1.12 tag replay.
- Main public Consumer gains one cross-product marker covering all 11 calls and
  three inferred legacy method references, required in the archive and normal
  native/Linux reproduction gates. Existing markers remain mandatory.
- Native/Linux root and shared-state event checks enforce exact additions;
  WASI roots retain full per-product counts and parameter populations.
- Fresh compiler graph: all 19 existing graph files and 3,037 retained
  relationships and 2,369 retained symbols must match the DX-A semantic baseline.
  Permit exactly 11 reviewed public method declarations and their 11 membership
  links; expected totals 2,380 symbols, 3,048 relationships, 1,846 authored
  declarations. These are expectations, not measured candidate compiler output.
  Reject other additions, omissions, owner changes, availability changes, type
  changes and relationships. All 14 DocC catalogs and DX-A guide gates continue.
- Full native/Linux CI, standard WASI and ordinary compiler-negative probes
  remain mandatory before release. Local Python harness controls are synthetic
  negative/positive tests, not compiler or runtime evidence. Swift 6.2.1 parser
  checks do not qualify the required Swift 6.4+ toolchain.
- No performance assertion; controlled comparison/disposition remains a release
  gate. Optional Codable reports, labelled integer factory, report mapResult and
  all DX-C proposals are outside this wave.
