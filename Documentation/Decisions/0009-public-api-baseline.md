# ADR 0009: Public API baseline for 2.x

- Status: accepted for 2.0.0-beta.1 (#200)
- Tracking: [#200](https://github.com/ThorFuchs/Swift-JSON/issues/200)

## Context

1.x guarded its public API with additive symbol-graph checks per feature (DX-B,
DX-C, H01, preview model). They were retired in #181 because 2.0 changes the API on
purpose. From the first beta on, the API is frozen: a change must be visible and
deliberate in review, not discovered by clients.

## Decision

1. `Documentation/Architecture/PublicAPI.txt` lists every authored public
   declaration and every conformance of the library products and JSONDSLCore, one
   sorted line each: module, kind, path, declaration (or conformance target).
2. `Scripts/public_api.py` builds the listing from the macOS symbol graphs that the
   docs lane already extracts. `Scripts/build_documentation.py` compares it with the
   committed file and fails on any difference, naming added and removed lines.
3. The lane writes the actual listing to `.build/handoff/docc/PublicAPI.txt`. An
   intended change commits that file (from the lane's artifact, or with
   `python3 Scripts/public_api.py <graphs> --write` on a Mac) in the same pull request.
4. Between the beta and 2.0.0 only additions are expected; a removed or changed line
   needs a reason in the pull request. After 2.0.0, removals wait for 3.0.

## Consequences

- Every public API change shows up as a reviewable diff of one text file.
- Linux symbol graphs differ (no FoundationModels, CoreTransferable), so the
  baseline is macOS only; Linux-only API differences are not covered.
- Counts and paths of overloads are listed by declaration, so a renamed parameter
  label appears as one removed and one added line.
