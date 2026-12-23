# ``JSONCommands``

The `swift-json` commands as a library: run them in-process and get exactly what
the CLI prints.

## Overview

``JSONCommand`` is one command in its CLI spelling plus the named files it
refers to. Build it with a typed factory or parse the CLI spelling, then run it
on a document:

```swift
import JSONCommands

let result = await JSONCommand.jsonPath("$.store.book[*].author").run(on: bytes)
if let failure = result.failure {
    print(failure)                        // swift-json: compile: jsonpath.…
} else {
    for match in try result.jsonPathMatches() { print(match.path, match.value) }
}
```

The library and the `swift-json` executable run the same engine, so
``JSONCommandResult/output``, ``JSONCommandResult/diagnostics`` and
``JSONCommandResult/exitStatus`` are byte for byte what the executable writes to
stdout and stderr and returns. A non-zero status is a result, not an error:
`validate` returns 1 for an invalid document, `diff --check` 1 for documents that
differ and `pointer --allow-missing` 4 for no match. Only ``JSONCommandResult/failure`` describes a failed run;
``JSONCommandResult/get()`` throws it.

The library performs no file or process I/O. The document is the command's
standard input, files such as a schema or patch come from ``JSONCommand/files``,
and `--output` destinations come back in ``JSONCommandResult/files``. A path the
command does not carry fails with category `io` and code `openInput`.

Runs are bounded by a ``JSONCommandLimits`` profile, the same `conservative`,
`balanced` and `offline` profiles as `swift-json --limits`, and end with category
`cancelled` (exit status 130) when their task is cancelled. They run off the
caller's actor.

``JSONCommand/shellCommand(file:)`` spells the command for a terminal, so an app
can offer "run this in the shell".

## Topics

### Developer tasks

- <doc:DeveloperTasks>
- <doc:RunningCommands>

### Commands

- ``JSONCommand``
- ``JSONCommandLimits``

### Results

- ``JSONCommandResult``
- ``JSONCommandMatch``
- ``JSONCommandFailure``
