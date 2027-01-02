# Run swift-json commands in-process

Give an app, a server or an agent the same commands as the terminal, with the
same output.

## Overview

A ``JSONCommand`` is a CLI spelling plus the files it names. Run it on the bytes
of a document; the result holds what `swift-json` writes to stdout and stderr
and the exit status it returns:

```swift
import JSONCommands

let store = #"{"book": [{"title": "Sayings", "price": 8.95}]}"#
let cheap = try await JSONCommand.jsonPath("$.book[?@.price < 10].title")
    .run(on: store)
    .get()
for match in try cheap.jsonPathMatches() {
    print(match.path, match.value)        // $['book'][0]['title'] "Sayings"
}
```

### Exit statuses are results

Like the CLI, some commands use the exit status to answer: `validate` returns 1
for an invalid document, `pointer --allow-missing` 4 when nothing matches and
`query --exit-status` 1 or 4 for a false or missing last value. These runs
completed, so ``JSONCommandResult/failure`` is `nil` and
``JSONCommandResult/get()`` does not throw. A failure (exit status 2 or above)
carries the CLI's category, code and, for resource limits, the metric:

```swift
let result = await JSONCommand(arguments: ["format", "--indent", "9"]).run(on: "[]")
result.failure?.category                  // .usage
result.diagnosticsText                    // "swift-json: usage: invalidIndentation\n"
```

### Look at an unknown document

``JSONCommand/inspectShape(at:maxRows:)`` counts the member names and kinds in the
rows of an array. ``JSONCommand/inspectStructure(at:maxDepth:maxNodes:)`` lists the
nodes with their JSON Pointers. Both reports state in `coverage` how much of the
document they examined:

```swift
let shape = try await JSONCommand.inspectShape(at: "/book").run(on: store).get()
print(shape.outputText)                   // {"version": 1, "inspection": "shape", …}
```

### Derive a schema from data

``JSONCommand/inferSchema(options:)`` writes a JSON Schema that every record of the
input satisfies, ready for ``JSONCommand/validate(schema:resources:maxIssues:)``:

```swift
let schema = try await JSONCommand.inferSchema().run(on: store).get()
let check = JSONCommand.validate(schema: schema.output)
```

### Write an example for a schema

``JSONCommand/schemaExample(seed:resources:assertsFormats:provenance:layout:)`` writes a
value that the validator accepted. A seed varies it:

```swift
let example = try await JSONCommand.schemaExample(seed: 7).run(on: schema.output).get()
```

### Write Swift types for data

``JSONCommand/types(framing:enumLimit:formats:options:)`` writes `Codable` types that
decode every record. ``JSONCommand/typesFromSchema(options:)`` takes a schema instead:

```swift
var options = JSONCommand.TypesOptions()
options.rootName = "Store"
let source = try await JSONCommand.types(options: options).run(on: store).get().outputText
```

### Convert to and from CBOR

``JSONCommand/cborEncode(deterministic:numbers:)`` writes bytes, so read
``JSONCommandResult/output`` instead of the text.
``JSONCommand/cborDecode(deterministic:substitutes:layout:)`` gives JSON again, and
``JSONCommand/cborNotation()`` shows any item, also one that JSON cannot hold:

```swift
let encoded = try await JSONCommand.cborEncode().run(on: store).get().output
let notation = try await JSONCommand.cborNotation().run(on: encoded).get().outputText
```

### Build a menu from the commands

``JSONCommand/capabilities()`` describes every command with its options, accepted
values and defaults, written from the table the argument parser uses:

```swift
let report = try await JSONCommand.capabilities().run(on: []).get()
print(report.outputText)                  // {"version": 1, "executable": {…}, …}
```

### Files without a file system

The library never reads or writes files. The document is standard input. A
schema, a patch or schema resources travel inside the command as
``JSONCommand/files``; the typed factories name them (`schema.json`,
`patch.json`, `resource-1.json`, …). A path the command does not carry fails
with category `io`. `--output out.json` is captured in
``JSONCommandResult/files`` instead of written.

### The same command in a terminal

``JSONCommand/shellCommand(file:)`` spells a command for a POSIX shell, so an
app can show the line a person can paste into a terminal:

```swift
JSONCommand.jsonPath("$..id").shellCommand(file: "data.json")
// swift-json jsonpath -- '$..id' data.json
```

### Limits and cancellation

Each run uses one of the CLI's limits profiles (``JSONCommandLimits``,
`balanced` by default) unless the arguments pass `--limits` or
`--limits-file`. Cancelling the task ends the run with category `cancelled`
and exit status 130. Runs execute off the caller's actor.
