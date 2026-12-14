# Maintenance CI and build incidents

The `main` branch carries development source. The `release/1.6` branch carries
API-compatible maintenance of the eight-library 1.6 line. Version headings and
source branches do not establish publication; official release metadata and
matching assets identify a published stable version.

## Automatic qualification

Native and Linux workflows run on pushes to `main` and `release/1.6`, on pull
requests, and through their existing manual dispatch. Each source line retains
its own product inventory and complete source identity. Require Native native,
safety, docs and the event-appropriate Git-free archive scope below, plus normal/safety Linux checks on both
ARM64 and x86_64. Match receipts and event populations to the actual PR or branch
execution, keeping synthetic merge and admitted commit identities distinct.

The native documentation lane qualifies both lines. Its Pages publication job
keeps the existing main-only condition; maintenance pushes must not replace the
development website. A skipped Pages publication on a maintenance branch is
expected. Required product qualification must still execute and pass.

Composition has a separate execution matrix lane on macOS and on each Linux
architecture. Native and archive jobs have 90-minute limits; safety, docs,
composition and Linux jobs retain their 60-minute limits. The five non-archive
Native execution lanes and all six Linux execution jobs retain every command and fixture.
### Consolidated qualification gates — migration stage A

Each workflow first executes the same source-only `source-preflight` lane on a
cheap Ubuntu runner: full-history public inventory, generated CLI source
identity, qualification-harness tests and event-receipt tests. The checked-out
SHA must equal the workflow SHA. Source receipts are uploaded even on failure.
Only a successful preflight admits six execution jobs in each workflow.
Native/Linux environment preflight, exact counts, consumers, safety and the
selected archive scope still run independently.
The two preflights are intentionally independent jobs using one script contract;
there is no cross-workflow artifact reuse or stale-success fallback.

`Native / qualification` and `Linux / qualification` are the canonical final
gates. Both require preflight and the entire respective execution matrix to
succeed. Failure, cancellation, skip or missing result on either dependency
must not yield a successful gate. During migration, the three protected Native
contexts (`Native / native`, `Native / safety`, `Native / docs`) remain identical
fail-closed aliases. The redundant Native archive status alias and four Linux
status aliases are replaced by the canonical gates; their execution lanes are
not removed. The main ruleset observed before migration requires only the three
Native legacy names; external status consumers should migrate to the canonical
names. Pages still depends on the complete native gate matrix and only publishes
on main. No repository protection is changed by workflow edits.

Migration order: qualify this workflow change with all legacy required names
present, observe both canonical checks on actual main/PR runs, then require both
canonical checks in the main ruleset before removing the three old names.
Retain strict up-to-date and no-bypass protection. Only after the new ruleset is
confirmed may the remaining aliases be removed in a reviewed change. Do not
merge through a missing or failed Linux qualification just because the old
ruleset requires only Native aliases.

### Linux-first development CI — stage C

The `xcode-27` image has few runners, and development PRs queued for hours on
six macOS jobs. Portable gates do not change with the host, so development CI
(pull requests to main and pushes to main) runs them only on Linux x86_64 and
arm64: `linux` (the native command list without the Apple-only probes, plus
Linux source reproduction), `linux-safety` and `composition`. The Native matrix
then has three jobs:

- `apple`: complete macOS release build and debug build with tests, the whole
  `JSONHTMLTests` product (107 functions on Apple hosts, of which 16 need PDFKit,
  AppKit or CoreTransferable), the CLI tests and subprocess qualification on
  Darwin I/O, the Apple SDK ownership/reader and CLI ownership probes, the Apple
  export compiler/API qualification and the mobile consumer.
- `docs`: DocC and the Pages site. The public API differs on Apple hosts, so
  documentation stays native.
- `platform-floor`: macOS 15 / iOS 18 minimums and the iOS cross-builds.

Maintenance PRs and pushes for release/1.6, explicit workflow_dispatch and any
other event keep the complete Native matrix (`native`, full `archive`, `safety`,
`docs`, `composition`, `platform-floor`, `apple`). A release candidate still
needs the manual full Native dispatch described below.

Because the portable gates now live in Linux CI, the main ruleset must require
`Linux / qualification` together with the Native contexts. The Native gate
names are unchanged, so no protected context disappears.

### Archive qualification — migration stage B

For automatic development PRs (including stacked development PRs) and pushes
to main, the sixth Native matrix slot is `archive-pr`. Maintenance PRs targeting
release/1.6, maintenance pushes and explicit workflow_dispatch runs retain
`archive` (full native). Any other event defaults to the full scope. The older
maintenance branch keeps its own workflow until separately updated. Both scopes
use the same archive builder, safe extraction, process-group timeout and source
receipt machinery. Both must produce verified manifest coverage, deterministic
byte-equal archive construction, a fresh extraction outside Git and byte-equal
archive reconstruction after the child execution. No cache or receipt is reused.

The scoped child lane `archive-consumer` runs public inventory and generated CLI
identity checks and builds/runs the existing Release Examples/Consumer against
the extracted package. It checks the complete source manifest, null Git identity,
run identity, exact three command exits, raw log hashes and all six existing
consumer completion markers. The receipt and artifact names explicitly identify
the consumer scope. A scoped archive is **not** a full native reproduction or
release approval. The normal native lane, safety, docs, composition, platform-floor
and both Linux architecture matrices (including Linux reproduction) are unchanged.

For an exact release candidate, manually dispatch Native CI on its selected
candidate branch/ref. Verify the actual checkout/receipt commit is the candidate,
the `Native execution / archive` job succeeded, and its artifact contains
`scope_id: full-native`, the full native child receipt, source identity and all
existing ownership/reader probes. A direct `Scripts/ci.py --lane archive` on the
exact supported host is also the full replay. Neither a green automatic gate nor
`native-archive-pr` substitutes for this independent release witness.
[Release qualification](../../RELEASING.md) remains mandatory; no workflow
creates a tag or publishes a package release. Never reuse a receipt across
different source, toolchain, execution scope or independent extraction.
The two stages remain review candidates until their respective actual hosted
checks and the maintainer's admission are recorded.

This separation follows the 1.8 PR74 execution at `48dca4d`: the normal native and
both Linux lanes passed, but the native and x86 Linux jobs reached their one-hour
job limits during the appended composition step. Native's nine-command composition
receipt had completed just before cancellation; x86 had completed only five of
nine commands. Preserve those cancelled checks and partial receipts. They are not
retroactively green, and the successor must qualify its actual source. Moving
the unchanged composition commands to a separate job does not waive them or
extend a timeout. It does not qualify held runtime/performance/allocation gates.

If an expected automatic run is absent, inspect the branch/event/commit and
workflow filters. Existing manual dispatch may qualify the exact source while
investigation proceeds, but it does not prove that automatic triggering works.
Do not change protections or acceptance criteria to obtain a passing status.

## Interpret observations accurately

A watcher timeout, failed status request or unavailable artifact is an observation
failure. Query the same run and attempt to learn the actual job state. Use completed job conclusions for CI status and the failing command/receipt to
classify build, test or infrastructure failures.
Never request another execution merely because the observer disconnected.

Wait for evidence collectors before comparing their outputs, and complete asset
assembly before checking links/hashes and sealing a return. Record missing
measurements as unavailable rather than assigning inferred values.

## Retain build incidents

On 2026-11-11 Linux jobs on both hosted architectures failed before source
checkout because Ubuntu mirror names did not resolve; an unchanged-source retry
failed the same way. A separate diagnostic observed the same resolution failure
on the hosted runners and in the pinned Swift container, while github.com
resolved. The [diagnostic](https://github.com/ThorFuchs/Swift-JSON/actions/runs/43060752165)
successfully set up CPython 3.12.16 and imported the required standard-library
modules in that container on each architecture. The Linux workflow uses the
pinned setup action and exact interpreter version, preserving the Swift image,
execution lanes and fail-closed gates. Setup and the full Linux runs must still
pass for each actual source revision; this diagnostic is not a Linux test pass.

The same day's Git-free native reproduction exceeded its former 3,300-second limit,
and the separate native job completed with almost no time left in its 60-minute
job. The native and archive job limits are now 90 minutes; the nested native
replay has 5,000 seconds and the outer archive command 5,200 seconds, leaving
time for evidence and artifact upload.
Cleanup then reported a directory-not-empty error while a child build was still
running. The reproduction now stops its ordinary process group and records the
timeout and partial command evidence. The complete reproduction requirement
remains in force; this repair is not an
archive qualification pass.

One Linux Swift 6.4 build-planning SIGSEGV was observed in
[the original job](https://github.com/ThorFuchs/Swift-JSON/actions/runs/39039959928/job/117417228489).
The complete unchanged normal and composition scope subsequently passed in
[a separately recorded execution](https://github.com/ThorFuchs/Swift-JSON/actions/runs/39039959928/job/117469420886).
[Upstream Swift Build issue 1786](https://github.com/swiftlang/swift-build/issues/1786)
describes a corresponding Linux planning/libdispatch crash family. Signature
correspondence supports investigation; it does not prove the exact corrupting
operation in this incident. No library source repair or upstream fix is claimed.

For a new incident, preserve source/tree, image/tool versions, exact command,
exit/signal, full log and execution identity. Distinguish build-process crashes,
frontend diagnostics, expected compiler rejections, runtime failures and test
assertions. Any justified unchanged-source reproduction is a separate recorded
attempt under a bounded plan. Preserve failures, stop on recurrence, and never
retry indefinitely or weaken gates. A toolchain/backend/flag change needs its
own reviewed qualification; a later pass does not rewrite the original failure.

## Maintenance publication

Use normal reviewed PR integration and qualify the actual resulting maintenance
source. Preserve old candidates and bind final source, documentation, evidence,
notes and checksums to the selected release target. A clean revision consumer is
preparation; verify exact version-tag resolution after publication. Follow
[the release process](../../RELEASING.md) for deliberate tag/release publication.
