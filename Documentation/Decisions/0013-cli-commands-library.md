# ADR 0013: The CLI commands are the public JSONCommands library

- Status: accepted for 2.1.0 (issue #182; owner go 2026-12-18)

## Context

`JSONCLIEngine` held every `swift-json` command but was package-private, and it
read files, stdin and argv and wrote stdout/stderr itself. Apps (the DataDocs
query console), server adapters and agents that want the same commands had to
rebuild them on the public libraries and copy the CLI's output format, which
drifts.

## Decision

1. A new product `JSONCommands` exposes `JSONCommand` (CLI spelling plus named
   in-memory files, typed factories, `parse(arguments:files:)`,
   `shellCommand(file:)`) and `run(on:limits:) async -> JSONCommandResult` with
   the exact stdout/stderr bytes, exit status, `--output` files and a typed
   `JSONCommandFailure`.
2. The engine does no I/O. Commands talk to a package `CLIHost` protocol
   (open input, open staged or standard output, write diagnostics). The engine
   keeps all accounting: every byte read or written is charged as before.
3. `JSONCommands` uses an in-memory host. The POSIX host (nonblocking
   descriptors, atomic staged installation, bounded stderr) and argv decoding
   move to the package-private `JSONCLIHost`, linked only by the executable and
   the CLI tests. The executable is `CLIProcess.run()` plus signal handling.
4. `run` reports failures in the result instead of throwing, because a failed
   command still has diagnostics, a report and an exit status a console shows.
   `get()` turns a failure into `throws(JSONCommandFailure)`. CLI failure
   categories (usage, compile, io, …) are wider than `JSONFailure`'s.

## Consequences

- New commands are added once, in the engine, and are immediately library API.
- The CLI's exit codes, diagnostics and report formats become library contract.
- The in-memory host stages `--output` like the POSIX host (no overwrite
  without `--overwrite`, no input/output collision), so the same arguments fail
  the same way.
