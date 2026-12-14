# Published 1.12.0 and 1.12.1 — release provenance

The actual published release metadata and qualification receipts supersede dated
preparation-stage status text in the immutable source archives. They do not
change any source-bound acceptance criteria.

| Release | Published UTC | Protected commit | Qualified tree |
| --- | --- | --- | --- |
| [1.12.0](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.0) | 2026-12-11 21:32:30 | `ab947bb03ecf23799d0c01d88d8fe335d153631d` | `e991f74bc2c6738583c59fa99dd5b300c42fe615` |
| [1.12.1](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1) | 2026-12-12 14:24:59 | `1b3202a7f5c9adcaf21a8aa5c2303eacea5d01de` | `963a2a1da796b5ef8f035f764de7b8aca94a4ce5` |

1.12.1 annotated tag `ba543b96e772c64d12ef84ee27479c99e1d5bc67`; release ID 479520317, regular stable, Latest at publication. The 1.12.0 tag object `3f027653962a69cccd20e934fa1d062c6e0a3ab7` remains unchanged.

- [1.12.0 qualification and publication](https://github.com/ThorFuchs/Swift-JSON/pull/136#issuecomment-7635688201); [exact public dependency 80/80 runtime witnesses](https://github.com/ThorFuchs/Swift-JSON/pull/136#issuecomment-7651469625).
- [1.12.1 admission](https://github.com/ThorFuchs/Swift-JSON/pull/141#issuecomment-7651289993); [post-merge CI](https://github.com/ThorFuchs/Swift-JSON/pull/141#issuecomment-7652818483); [binary readback](https://github.com/ThorFuchs/Swift-JSON/pull/141#issuecomment-7653165059); [publication readback](https://github.com/ThorFuchs/Swift-JSON/pull/141#issuecomment-7653286996).
- [Native main](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48973850403), [Linux main](https://github.com/ThorFuchs/Swift-JSON/actions/runs/48973850412); 20/20 jobs and 184/184 full execution commands, exact published tree. Full Git-free archive, WASI, numeric calibration and controlled ABBA passed before integration. No performance waiver. The 12 workload median latency changes range from -5.22% to +4.69%, 10 instrumented retention peaks unchanged; not a statistical equivalence or RSS claim.
- 1,891 authored public declarations, 2,425 symbols, 3,094 relationships and 14 catalogs; exact public graph parity with 1.12.0. Native/Linux/WASI root counts 1,245/1,229/1,136 per configuration (408/408/371 parameter invocations). WASI full roots on Node, scoped probes/consumers on WasmKit; no full CLI/WASI guarantee.

The actual released source archive SHA-256 is `9ee18a96c0e1c4c59692532c2a3733cc9cbed81e909ecae4f5bb02970d69a1e2` and compiled DocC archive SHA-256 is `f6d300263f9a71c41b113c47f35426c558698f0d80f68b614921c91f53ab5be3`. Use the release's `SHA256SUMS`, DocC manifest and [public qualification JSON](https://github.com/ThorFuchs/Swift-JSON/releases/download/1.12.1/Swift-JSON-1.12.1-qualification.json).

Post-release work in [#142](https://github.com/ThorFuchs/Swift-JSON/issues/142) is separate: public 1.12.1 exact-tag consumers, refreshed stable documentation, and new kit acceptance/publication. No claim that these gates have passed follows from the library release.
