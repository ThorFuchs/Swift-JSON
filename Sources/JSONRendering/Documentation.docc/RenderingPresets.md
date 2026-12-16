# Explicit rendering presets

The static syntax preset explicitly selects complete, formatted, script-free output without activated links or optional previews. The interactive preset is equivalent to the existing base options. Both preserve supplied finite limits and title/theme choices; neither changes existing defaults.

```swift
// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

let input = try JSON.parse("[9007199254740993,null]")
let staticHTML = try JSONHTMLRenderer(options: .staticSyntax()).renderStringWithReport(input)
let interactive = try JSONHTMLRenderer(options: .interactiveInspection()).renderStringWithReport(input)
let ordinary = try JSONHTMLRenderer(options: .init()).renderStringWithReport(input)
precondition(staticHTML.result.contains("9007199254740993"))
precondition(!staticHTML.result.contains("<script"))
precondition(interactive.result == ordinary.result && interactive.statistics == ordinary.statistics)
print("DXC04 HTML PASS")
```
