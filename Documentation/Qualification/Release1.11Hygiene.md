# 1.11 release hygiene — R03

This cleanup starts from the frozen predecessor `7234de29a8781232f244014a7678dffc57e30b6d`,
Git tree `933465bfc1cb7d6ed153b001ce96a5517953a415`. Its 1,622 source-file
hashes were checked against full-native archive artifact 16426792515. The
predecessor remains the rollback candidate; all prior execution receipts
remain bound to that source. This document does not admit a release.

## Findings and changes

- Compiler documentation artifact 16422200718: 1,835/1,835 authored public
  declarations documented, all required named parameters covered, all 14
  catalogs converted without diagnostics, 41/41 guide articles directly
  curated under their modules and present in the compiled archives. No
  public declaration was removed to improve coverage.
- Synchronize three new candidate README examples with their DocC guides;
  the existing compiled consumer now has 19 executable fences. Add an exact
  source-fence drift check and a compiled guide-curation guard to docs, with
  negative regression fixtures. The existing site index checks stay intact.
- Correct current contributor/support/CI/tooling/platform and product
  summaries. Preserve historical inventories and stable 1.10.0 release links.
  Developer Kit refresh follows the actual published tag, not a self-referential
  commit pin.
- Supplemental SwiftSyntax scan (Swift 6.2.1 parser) over all 516 Swift files,
  including 235 production files, found 1,447 explicit package/private/
  fileprivate named declarations and three single-token candidates. They
  represent two independent orphans: JSONFingerprint and its compute method,
  and CLILeaseRefunds. Neither has a Swift caller in the complete source tree.
  The only live non-code JSONFingerprint reference was the numericWorkUnits
  accounting-site row. Remove that row and the unused package-only code, not
  any metric/profile, public cap probe, test or published API. Keep other
  qualification-only and historical code; lexical/syntax screening is not a
  whole-program reachability proof. Regenerate the CLI source identity.
- Developer Kit 0.2.0 stays byte-identical. Its 23 acceptance tests and
  deterministic plugin/skill builds were independently run; both rebuilds
  matched. All 50 recipe source bindings (48 unique paths) independently
  matched the 1,552-file archive receipt for the exact published 1.9.0
  commit f2a0d12da7028edfbcb0cb307f19a921a3a12d03 (artifact 13789251717).
  This is packaging and source-map evidence, not a new exact-tag recipe
  execution or plugin-host installation observation. No 1.11 compatibility
  claim is made for the existing kit.

## Release admission

New source manifest and CLI identity require fresh supported-platform CI,
full standard WASI and Git-free full archive evidence on this successor.
No test inventory, resource profile, workflow permission, branch protection,
root dependency or public declaration change is intended. Recompute final
DocC and release assets; do not publish predecessor assets under a new tree.
Controlled performance disposition and maintainer release authority remain
open. No tag or main merge follows from this hygiene work alone.
