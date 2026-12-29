# Work with CBOR

Read, write and convert CBOR data, for example from passkeys, tokens or devices.

```swift
import JSON
import JSONCBOR

let item = try CBOR.parse(bytes)
print(item)                       // {1: 2, 3: -7, -2: h'65ed'}
let x = item[-2]?.bytesValue      // the byte string
let again = try item.encoded()    // Data
```

``CBOR/parse(_:options:)`` accepts every well-formed item: any length form, and items of
indefinite length. The value does not keep these choices. Writing uses the shortest forms.
A text string must be UTF-8 and a map must not repeat a key; both are errors.

## Codable models

```swift
struct PublicKey: Codable {
    var type: Int, algorithm: Int, x: Data
    enum CodingKeys: Int, CodingKey { case type = 1, algorithm = 3, x = -2 }
}
let key = try CBOR.Decoder().decode(PublicKey.self, from: bytes)
```

A coding key with an integer becomes an integer key, any other a text key. `Data` is a
byte string, `Date` a tagged time (see ``CBOR/DateStrategy``), and `Decimal` and
`JSONNumber` stay exact. For data with a layout that no model describes, use a member of
type ``CBOR``. Models that adopt only `@JSONCodable` need `Codable` as well.

## An item with more bytes behind it

Some formats append data to an item without a length. ``CBORParser/parsePrefix(_:)``
reads one item and says how many bytes it took:

```swift
let (key, length) = try CBORParser().parsePrefix(authenticatorData.dropFirst(offset))
```

## Exact numbers

``CBOR/number`` gives the exact value of every number form: integers up to 64 bits, big
integers (tags 2 and 3), decimal fractions (tag 4), bigfloats (tag 5) and floating-point
values. ``CBOR/decimalFraction(_:limits:)`` writes one, for example for a price.

## CBOR and JSON

Every JSON value has a CBOR form, and converting back gives an equal value:

| JSON number | CBOR |
| --- | --- |
| integer from -2^64 through 2^64 - 1, also written `2.0` or `1e3` | integer |
| other integer, with at most 64 trailing zeros | big integer |
| number that a `Double` gives back with the same digits, such as `0.1` | floating-point value |
| any other number | decimal fraction |

``CBORFromJSONOptions/NumberPolicy`` can refuse or round the numbers that need a tag, for
receivers that know no tags. The spelling of a number is not kept.

The other direction refuses what JSON cannot hold and names its path. Choose substitutes
with ``CBORToJSONOptions``, one by one or all with ``CBORToJSONOptions/substituting``:

| CBOR | Substitute |
| --- | --- |
| byte string | base64url text, or base64 or hexadecimal text below tag 22 or 23 |
| integer key | its digits as text |
| tag without a JSON meaning, such as a date | its content |
| `undefined`, unassigned simple value, NaN, infinity | `null` |

A floating-point value `2.0` becomes the JSON number 2, so CBOR to JSON to CBOR gives an
integer. The sign of `-0.0` is lost on the same way.

## Signatures and hashes

Set ``CBORWritingOptions/isDeterministic`` for data that is signed, hashed or compared:
map keys are sorted by their encoded bytes, as in RFC 8949, section 4.2.1.
``CBORParsingOptions/requiresDeterministicEncoding`` refuses input in any other form. To
check a signature, keep the received bytes instead of encoding the value again.

## Untrusted input

Reading, writing, converting and coding use the finite limits of `JSONLimits`. A declared
length is compared with the bytes that are there before memory is reserved, and an
exponent never creates more digits than the limits allow. CBOR sequences (RFC 8742),
streaming and reading diagnostic notation are not part of this module.
