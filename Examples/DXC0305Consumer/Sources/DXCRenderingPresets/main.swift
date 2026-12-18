// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering

let input = try JSON.parse("[9007199254740993,null]")
let staticHTML = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .staticSyntax()).renderString(input, statistics: &statistics) }
let interactive = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .interactiveInspection()).renderString(input, statistics: &statistics) }
let ordinary = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer(options: .init()).renderString(input, statistics: &statistics) }
precondition(staticHTML.result.contains("9007199254740993"))
precondition(!staticHTML.result.contains("<script"))
precondition(interactive.result == ordinary.result && interactive.statistics == ordinary.statistics)
print("DXC04 HTML PASS")
