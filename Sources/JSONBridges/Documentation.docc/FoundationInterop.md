# Foundation interop

Move between exact ``JSON`` values and the `Any` graphs that `JSONSerialization`,
`UserDefaults`, notification `userInfo` and other Foundation APIs use.

```swift
import Foundation
import JSON
import JSONBridges

let graph = try JSONSerialization.jsonObject(with: Data(#"{"ok":true,"n":1}"#.utf8))
let value = try JSON(foundationObject: graph)
let back = try JSONSerialization.data(withJSONObject: value.foundationObject())
```

`JSON(foundationObject:limits:)` accepts `NSNull`, `Bool`, `String`, Swift integers
and floating-point numbers, `Decimal`, `NSNumber`, arrays and `String`-keyed
dictionaries. An `NSNumber` counts as a boolean only when Foundation created it from a
`Bool`, so `1` stays a number. Dictionaries have no order, so members are sorted by
key. The result is admitted under the given limits like parsed input; a container that
contains itself fails at the depth limit. Any other value throws ``JSONFailure`` with
code `wrongKind` instead of being dropped or stringified.

`foundationObject(limits:)` returns `[String: Any]`, `[Any]`, `NSNull`, `Bool`,
`String` and numbers: `Int` when the value is an integer in range, `UInt64` above
that, `Double` when binary64 holds it exactly, `Decimal` when Foundation's decimal
holds it exactly, and the nearest `Double` otherwise. Object member order is lost,
because Foundation dictionaries have none.

Number projections such as `Double(jsonNumber:policy:)` and `UInt64(jsonNumber:)`
live in the core JSON module since 2.0; see its numeric fidelity guide.
