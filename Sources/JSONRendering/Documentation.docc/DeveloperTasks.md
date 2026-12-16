# Developer tasks for JSONRendering

Runnable public examples using the shipped 1.11.0 surface.

Choose the smallest operation first; each example is a complete executable,
not a fragment requiring a hidden fixture or an internal import. Explicit limits,
failure, coverage and ownership boundaries remain part of the owning contract.

## Everyday

Start with the smallest public operation and a complete example.

### Render standalone inspection HTML

Products: `JSON`, `JSONRendering`. Imports: `JSON`, `JSONRendering`.

Render an exact value as standalone HTML and verify that a script-shaped string is escaped as data.

```swift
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
```

**Boundary.** The default is interactive structured inspection, not script-free output. Preview, print, link and CSP policies are explicit; use complete/static output when required. Never treat arbitrary JSON as executable markup.

## Control

Choose explicit limits, reports, plans, policies and evidence when they matter.

### Choose script-free static output

Products: `JSON`, `JSONRendering`. Imports: `JSON`, `JSONRendering`.

Select the existing formatted presentation explicitly instead of depending on interactive defaults.

```swift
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
```

**Boundary.** Rendering policies are not changed by this guide. Use the export/difference/annotation guides for native prepared data, source spans and comparison; PDF requires its separate explicit Apple backend and availability.
