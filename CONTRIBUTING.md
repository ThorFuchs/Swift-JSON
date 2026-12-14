# Contributing

Thank you for helping. Bug reports, documentation fixes and focused improvements
are welcome.

## Report a problem

Open a [GitHub issue](https://github.com/ThorFuchs/Swift-JSON/issues) with the
Swift-JSON version, your OS and architecture, `swift --version`, and a minimal
JSON input that reproduces the problem. Keep exact number and Unicode spellings
when they matter. Never include credentials or private data. Report security
issues privately; see [SECURITY.md](SECURITY.md).

## Make a change

1. Branch from `main` (or from `release/1.6` for a 1.6 maintenance fix) and open
   a pull request.
2. Add or update a Swift Testing test for every behavior change. Exercise the
   public API, not only internal access.
3. Run `swift build` and `swift test`. On macOS, `python3 Scripts/ci.py --lane apple`
   runs what pull request macOS CI runs; on Linux, `--lane linux` and
   `--lane linux-safety` mirror the Linux jobs.
4. Update `CHANGELOG.md` under "Unreleased".

Public API changes need documentation comments; README Swift examples are
compiled, so keep them in sync. Changes to public API, dependencies, platforms
or the process need a short ADR in `Documentation/Decisions/`. The rules for
the code are in [AGENTS.md](AGENTS.md); the behavior contracts are indexed in
[Documentation/README.md](Documentation/README.md).

## CI

Pull requests run Linux (x86_64 and arm64) and a short macOS lane. The full
macOS qualification runs after merge on `main`, and on demand through
"Run workflow" for the Native CI workflow on any branch. See
[ADR 0001](Documentation/Decisions/0001-lean-process.md).
