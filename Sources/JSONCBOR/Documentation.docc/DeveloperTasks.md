# Developer tasks for JSONCBOR

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Read and write CBOR

Products: `JSON`, `JSONCBOR`. Imports: `JSON`, `JSONCBOR`.

Encode a Codable model with integer keys, look into the item and keep a JSON number exact.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCBOR

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
struct PublicKey: Codable {
    var type: Int, algorithm: Int
    enum CodingKeys: Int, CodingKey { case type = 1, algorithm = 3 }
}
let bytes = try CBOR.Encoder().encode(PublicKey(type: 2, algorithm: -7))
try expect(Array(bytes) == [0xA2, 0x01, 0x02, 0x03, 0x26])
let item = try CBOR.parse(bytes)
try expect(item[3] == -7 && item.description == "{1: 2, 3: -7}")
let price = try CBOR(JSON.parse(#"{"price":1234567890123456.78905}"#))
try expect(price["price"]?.number == JSONNumber(parsing: "1234567890123456.78905"))
print("DX-A read-cbor PASS")
```

**Boundary.** One item in memory: CBOR sequences and streaming are not covered. Converting to JSON refuses bytes, most tags and non-text keys unless the options choose a substitute.
