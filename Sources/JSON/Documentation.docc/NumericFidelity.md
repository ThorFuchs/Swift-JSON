# Numeric fidelity

Project exact JSON numbers into Swift and Foundation number types with checked
initializers. Since 2.0 they live in the core JSON module (they were in JSONBridges).

```swift
let count: UInt64 = 9_007_199_254_740_993
let before = JSONNumber(integer: count)
let after = JSONNumber(integer: count) // Trusted construction, without an operation meter.
precondition(before == after)
let recovered = try UInt64(jsonNumber: after)
precondition(recovered == count)
let tenth = try JSONNumber(parsing: "0.1")
let rounded = try Double(jsonNumber: tenth, policy: .rounded)
let adoptedText = try JSONNumber.fromFiniteDouble(rounded)
precondition(adoptedText == tenth)
let decimal = try Decimal(jsonNumber: tenth)
precondition(decimal == Decimal(string: "0.1"))
```

Trusted `JSONNumber(integer:)` construction is exact and unmetered, with work and storage
growing with digit count. It is not an untrusted arbitrary-precision admission API.
FixedWidthInteger projection is integral, sign- and range-checked and bounded by
the same finite limits as JSONNumber.integer(as:limits:).

Decimal JSON 0.1 is mathematical one tenth. Binary64 0.1 is a different rational;
Double's shortest round-trip text is `0.1`. Adopting that text does not preserve
the exact binary rational. The default exact Double initializer rejects this
JSON decimal; `.rounded` explicitly permits finite rounding. NaN, infinities,
overflow, resource exhaustion and cancellation throw; none becomes JSON null.
Negative zero uses JSON's single mathematical zero identity.

Do not widen Float to Double to simulate a Float bridge. On the qualified toolchain
Float(0.1) renders `0.1`, while its widened Double renders `0.10000000149011612`.
Float, Float16, Float80 and CGFloat source bridges are deferred. The package-only
exactBinary helper stays private: promoting exact-binary source conversion needs
a separate bounded-work, admission and retained-digit correctness review.

Foundation Decimal has fixed precision and exponent bounds. Its initializer uses
the existing exact/rounded projection, including its limits. Decimal-to-JSON is
deferred pending a formatting, locale and admission contract. Conversions between
``JSON`` and Foundation's `Any` object graphs live in JSONBridges.

Each throwing initializer forwards one existing delegate and limits unchanged. It
creates no cache or hidden multi-stage quota. Use the owning APIs for reports;
logical retained bytes are distinct from RSS and caller work from owned work.

## Numbers for receivers that use binary64

JavaScript and most other JSON software read numbers as binary64. An identifier such
as `9007199254740993` arrives there as `9007199254740992`, without an error. The
I-JSON profile of RFC 7493 finds such values before they are sent, or on arrival:

```swift
let writer = JSONWriter(options: .init(interoperability: .iJSON))
_ = try writer.write([0.1, 9_007_199_254_740_991])
do { _ = try writer.write([9_007_199_254_740_993]) }
catch let failure { precondition(failure.code == .numberBeyondBinary64) }
```

A number passes when its binary64 value has the same shortest decimal spelling. Send
other numbers as strings, or accept lost digits with
``JSONInteroperability/NumberRule/binary64Range``. ``JSONInteroperability/iJSON`` also
refuses Unicode noncharacters. ``JSON/JSON/Decoder``, ``JSON/JSON/Encoder``,
``JSONParsingOptions`` and the streaming options have the same `interoperability`
setting, and it is off by default.

## Integers and floating-point values

``JSONNumber/isFloatingPoint`` tells a floating-point value from an integer
without changing the number's value. It is true for numbers built from a
`Double` or `Float` (the Codable encoders and
``JSONNumber/fromFiniteDouble(_:limits:)``) and for parsed tokens with a fraction
or an exponent, such as `2.0` or `1e3`. Template engines and other consumers that
print `2.0` for a float and `2` for an integer can rely on it. Equality, hashing
and the written spelling ignore it: a `Double` 2.0 is written `2`, as Foundation
writes it, so parsing that output again gives an integer.
