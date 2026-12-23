# ADR 0017: One command table for the CLI

- Status: accepted for 2.1.0 (issue #160, first part)

## Context

The argument parser held its option names in private dictionaries, `help` was written by
hand and `--version --json` carried a hand-written `features` list. Scripts and agents
had no reliable way to ask a build what it can do, and shell completions would have
been a fourth copy of the same names.

## Decision

1. `CLICommandTable` describes every command: forms, operands, options, accepted values,
   defaults and exit statuses. The parser accepts exactly its names and values.
2. `capabilities --json`, the `features` list, the command list in `help` and the
   completion scripts are written from the table. The help text of each command stays
   prose, and a test requires it to name exactly the options of the table.
3. `capabilities --json` is version 1. It only gains members; renaming or removing one
   needs a new version. It reads no input, limits file aside, and describes the build,
   not the machine.
4. Completion scripts are static text for bash (3.2 and later), zsh and fish. They never
   start `swift-json`, so completing is fast and works with any version on the path.
   They offer names, fixed values and files, not JSON Pointers or member names, which
   would mean reading documents while the user types.
5. The table is package-internal. The library offers the report as
   `JSONCommand.capabilities()`; typed Swift access can follow when an app needs it.

## Consequences

- A new option is one table entry plus its behavior and a help line.
- Accepted command lines and exit statuses are unchanged. A command line with two usage
  errors can name the other one first.
