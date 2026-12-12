# 1.12.1 — Consumer integration and diagnostic hardening candidate

Status: HOLD for supported qualification and publication. Base: protected
1.12.0 main commit `ab947bb03ecf23799d0c01d88d8fe335d153631d`, tree
`e991f74bc2c6738583c59fa99dd5b300c42fe615`. Do not merge until the actual
1.12.0 release and its post-release obligations are reviewed. Rebind the patch
onto the published base if intervening changes require it.

P01 adopts the narrowly scoped lexer repair from PR #138, preserving the donor
vectors and strengthened seeded replays. Token start offsets are absolute in
core documents and propagated through reports, native Codable, streaming and
CLI diagnostic projection. Standalone number parsing stays unlocated; no new
failure code or relaxed syntax admission. Focused streaming regression also
exposed pre-existing silent EOF loss of a pending second-or-later scalar in
whitespace-separated framing. End an inter-record tail only when the token
machine has not started a root; otherwise run the existing EOF path. Preserve
valid trailing whitespace, reject truncated scalars, retain valid final numbers.
P02 addresses #139 with explicit finite
budget tuning and a separate four-workload calibration tool. No published
profile, metric, weights or default capacity changes. JSONC (#140) is separate.

Require exact 1.12 API graph preservation: 1,891 authored declarations, 2,425
symbols, 3,094 relationships and 14 catalogs. Six new test functions (five
portable to WASI) supplement all previous cases: expected root function counts
1,245 Native / 1,229 Linux / 1,136 WASI; parameter populations 408/408/371.
Shared-state counts remain 81/80. Run supported full Native/Linux/DocC/safety,
full WASI, Git-free native archive and matched performance before release.
Execute the calibration tool on supported source, preserving all eight cells,
command exits, exact source and environment. Document observed boundaries, not
an input-size guarantee. All new identities are checked in Native and WASI;
no prior qualification receipt is a substitute for this candidate's execution.
No merge/tag/publication follows from preparation.
