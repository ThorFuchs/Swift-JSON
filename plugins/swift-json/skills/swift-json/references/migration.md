# From 1.x to 2.x

Use this page in two directions. On a consumer that stays on 1.x, write the 1.x
names. When the user asked for the upgrade, change the requirement to
`from: "2.2.0"`, work through the steps and compile after each group.
The library's [migration guide](https://github.com/ThorFuchs/Swift-JSON/blob/2.2.0/Documentation/Migration/2.0.md)
is the complete list; the releases 2.1 and 2.2 only add to 2.0.

## Order of work

1. Record the consumer's tests and any stored or compared JSON output on 1.x.
2. Raise the requirement. 2.x needs Swift 6.2+; releases up to 1.13.0 needed 6.4.
3. Rename products and imports, then reports, then DSLs and numeric calls.
4. Search for `CancellationError`, for `switch` over failure codes and for custom work quotas.
   The compiler finds only the missing `default`, not the other two.
5. Compare written output: number spelling, `Decimal`, `URL` and `Double` changed.
6. Run the consumer's tests. Report what changed on purpose, such as golden files.

## Names

| 1.x | 2.x |
| --- | --- |
| product and import `JSONNavigation` | `JSONInspection`; type names are unchanged |
| product and import `JSONHTML` | `JSONRendering`; type names are unchanged |
| `fooWithReport(args)` | `foo(args, statistics: &statistics)`, or wrap it in `JSONOperationReport.collecting` to keep a report |
| `readWithReport { }` | `read(statistics: &statistics) { }` |
| `applyingDocumentWithReport(to:)` | `applying(to:statistics:)` |
| `compileWithReport(raw)` | `compile(raw, statistics:)`; without statistics `compileRaw(raw)` |
| `parseTextWithReport`, `parseDataWithReport` | `parseText(_:statistics:)`, `parseData(_:statistics:)`; without statistics `parse(_:)` |
| `count.jsonNumber()` | `JSONNumber(integer: count)` |
| `value.jsonNumberFromRoundTripText()` | `JSONNumber.fromFiniteDouble(value)` |
| `import JSONBridges` for `UInt64(jsonNumber:)`, `Double(jsonNumber:policy:)` | `import JSON` is enough; JSONBridges now converts Foundation `Any` graphs |
| `JSONValueDSL.object { Field("a", 1) }`, `.array { Element(1) }` | `JSON.makeObject { JSONField("a", 1) }`, `JSON.makeArray { JSONElement(1) }` |
| `JSONSchemaDSL.document { Schema.type(.object) … }` | typed components: `JSONObjectSchema { JSONProperty("a", required: true) { JSONIntegerSchema() } }.document()` |
| `Schema.reference("#/$defs/x")` | `JSONReference("#/$defs/x")` |
| `OpenAIJSONSchemaBridge(profile:)` | `JSONProviderSchema(profile:)` with one `fragment` method |

`JSONExportDocument.prepareWithReport` and `preparingPDFWithReport` keep their names.

## Behavior

| Topic | 1.x | 2.x |
| --- | --- | --- |
| Cancellation in library work | `CancellationError` | `JSONFailure` with `isCancellation`; a caller callback's own error still passes unchanged |
| Failure codes, categories, domains | exhaustive enums | open structs; a `switch` needs `default` |
| Written numbers | `1e-1`, `1e2`, `25e-1` | `0.1`, `100`, `2.5`; an exponent only beyond 21 integer digits or below 10^-6 |
| `writesPlainConstructedIntegers` | opt-in | no effect; plain spelling is the default |
| `Decimal`, `URL` in Codable | structural forms | number and absolute string, as Foundation; data stored by 1.x needs a migration |
| `JSON: Transferable` | in JSONHTML, with HTML and Markdown | in JSON, native JSON and text only |
| Work counters | per-byte accounting | rebuilt; measure custom work quotas again |

Values, equality, RFC 8785 canonical output, `.preserved` spelling, limits and
validation verdicts are the same.

The catch chain is the easiest to miss: code that rethrows `CancellationError` and
maps everything else to a domain error or HTTP 400 now maps cancellation too. Add a
clause for `JSONFailure` where `isCancellation` before the general one, and test it.
The typed-cancellation [recipe](recipes.md) shows the check.
