// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let value = JSON.string("<script>alert(1)</script>")
let html = try JSONHTMLRenderer().renderString(value)
try expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
try expect(!html.contains("<script>alert(1)</script>"))
print("DX-A render-inspection PASS")
