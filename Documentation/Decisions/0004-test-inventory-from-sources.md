# ADR 0004: Test inventory from sources, no pinned counts

- Status: accepted (#189)
- Follows: [ADR 0001](0001-lean-process.md), "simplifying them further is follow-up work"

## Context

CI compared every `swift test` run with hand-maintained numbers: per-module
function counts for macOS, Linux and WASI, shared-state and QA counts,
parameterized case counts per function, and lists of named test functions
(`TestDiscovery.json`, `testing_events.py`, `*Cases.json`, the 1.5.1 restoration
list). Every pull request that added or renamed a test had to bump them, and the
2.0 work touched `TestDiscovery.json` in every PR. About twenty `ci.py` lanes and
a dozen scripts and tool packages were no longer run by any workflow.

## Decision

1. `Scripts/test_inventory.py` reads every `@Test` function from the test
   sources, evaluating `#if` blocks per platform (macOS, Linux, WASI). An unknown
   build condition is an error, not a guess.
2. An unfiltered `swift test` run must execute exactly that inventory. A filtered
   run must execute every matching function, nothing outside the inventory, and
   at least one function per filter alternative. The set of parameterized
   functions must match. The event reader still rejects issues, skips, missing or
   repeated starts and incomplete cases.
3. `ci.py` keeps only lanes a workflow runs, the archive child lane and the
   manual `wasm` lane. Scripts and tool packages no lane reaches are removed;
   the generators and fixture importers stay as provenance tools.
4. Self-tests check that every declared test method ran instead of a fixed count.

## Consequences

- Adding, renaming or removing a test needs no other file change.
- A test that exists but does not run (wrong `#if`, unbuilt target, too narrow
  filter) still fails CI, by name.
- No longer checked: the number of cases inside a parameterized test, and that a
  specific named test was not deleted. Review sees both in the diff.
- Removed tools stay available in Git history (`b6dfadf` and earlier).
