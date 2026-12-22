# ADR 0001: Lean process and CI

- Status: accepted by the maintainer on 2026-12-14
- Model: [Swift-JSON-Vapor ADR 0001](https://github.com/ThorFuchs/Swift-JSON-Vapor/blob/main/Documentation/Decisions/0001-lean-community-baseline.md)
- Historical records: commit [`b6dfadf`](https://github.com/ThorFuchs/Swift-JSON/tree/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation)

## Context

The library is in good shape, but the process around it had grown heavier than
the code: per-release plans and qualification records, a contributor file that
was mostly release history, and a Native CI that ran six macOS jobs for every
pull request. The macOS runner is the scarce resource; a pull request waited
about an hour per run and runs were often cancelled before finishing. That made
every change slow and outside contributions practically impossible.

## Decision

1. **Tests and CI are the evidence.** New work does not add qualification
   dossiers, publication records, receipts in Git or per-release plan documents.
   A change is done when its Swift Testing cases exist and CI is green.
2. **Pull requests run a short macOS lane.** Native CI runs `apple` (Apple
   toolchain build, debug and release tests, Apple-only probes) and `docs` when
   documentation inputs changed. Linux keeps the portable qualification,
   safety and composition lanes on x86_64 and arm64.
3. **Full qualification is unchanged, but moves off the pull request path.** The
   complete six-lane Native matrix runs on every push to `main` and release
   branches, on pull requests into release branches, and on manual dispatch. A
   release candidate is dispatched once before tagging.
4. **Keep contracts, drop history.** `main` keeps the behavior contracts, the
   developer guide, release notes, provenance and every file that a script, test
   or catalog reads. Historical release and qualification records stay at
   `b6dfadf`; existing links point there.
5. **Short decisions.** Public API, dependency, platform or process changes get a
   short ADR in this folder.

## Amendment for documentation-only updates

A pull request into `main` or a push to `main` that changes only the root README,
site assets, identity artwork or DocC catalog contents runs the native `docs`
lane alone. The publisher and required checks remain in place. The catalog
compiler still needs Apple symbols from FoundationModels and CoreTransferable.
Linux retains preflight, portable tests, the aggregate gates and Pages deployment.

Mixed diffs, an unknown diff, changed build scripts and workflow edits retain
their regular checks. Renames include both paths. Release branches and manual
qualification always use the full matrix.

## Consequences

- A typical pull request occupies the macOS runner for one or two jobs instead
  of six, so feedback comes faster and fewer runs are cancelled in the queue.
- A regression that only the full Native lanes catch shows up on `main` right
  after merge instead of on the pull request. Dispatch Native CI on a branch
  when a change is risky (toolchain, platforms, archive or documentation build).
- Existing scripts and checks stay; simplifying them further is follow-up work.
