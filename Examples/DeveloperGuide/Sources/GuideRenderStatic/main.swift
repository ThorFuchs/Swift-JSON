// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let options = JSONHTMLRenderingOptions(layout: .syntax, presentation: .formatted)
let renderer = JSONHTMLRenderer(options: options)
let html = try renderer.renderString(.string("<script>alert(1)</script>"))
try expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
try expect(!html.contains("<script"))
try expect(html.contains("script-src 'none'"))
print("DX-A render-static PASS")
