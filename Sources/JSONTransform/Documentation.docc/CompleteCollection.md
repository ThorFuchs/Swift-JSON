# Complete transform collection

Retain all ordered outputs under the invocation limits. Provider effects are not rolled back; a late error never returns a successful partial collection.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform

let plan = try JSONTransformProgram.compile(".[], .[0]")
let report = try plan.collectComplete(input: try JSON.parse("[1,null]"))
precondition(report.result.map(\.value) == [1, .null, 1])
print("DXC03 Transform PASS")
```
