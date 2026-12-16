// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONRendering
import Testing

// Public consumer view of the preview model: no @testable import.
private let png =
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAH0lEQVR42mOwqmn//////wYGBob/Zzpc/jMxoAHCAgArzQlWwCUN4AAAAABJRU5ErkJggg=="

@Test func previewModelClassifiesValuesInPreorder() throws {
    let value = try JSONParser().parse(
        ##"{"color":"#336699cc","text":"**bold** and *it* $x_i^2$","image":""##
            + png + ##"","list":[1,"plain"],"n":null}"##)
    let model = try JSONHTMLPreviewModel(value)
    // root, color, text, image, list, 1, "plain", null
    #expect(model.values.count == 8)
    #expect(model.issues.isEmpty)
    #expect(model.values[0].content == .literal && model.values[0].inspectionPrefix == nil)
    guard case .color(let color) = model.values[1].content else {
        Issue.record("expected color"); return
    }
    #expect(color.red == 0x33 && color.green == 0x66 && color.blue == 0x99 && !color.isDerived)
    guard case .inlineText(let nodes) = model.values[2].content else {
        Issue.record("expected inline text"); return
    }
    #expect(nodes.first == .strong([.text("bold")]))
    #expect(nodes.contains(.emphasis([.text("it")])))
    #expect(
        nodes.contains(
            .math(.subSuperscript(base: .identifier("x"), subscript: .identifier("i"), superscript: .number("2")))))
    guard case .image(let image) = model.values[3].content else {
        Issue.record("expected image"); return
    }
    #expect(image.mediaType == .png && image.width == 4 && image.height == 4 && !image.bytes.isEmpty)
    #expect(model.values[4].content == .literal)
    #expect(model.values[5].content == .literal && model.values[5].inspectionPrefix == nil)
    #expect(model.values[6].content == .literal && model.values[6].inspectionPrefix == "plain")
    #expect(model.values[7].content == .literal)
    #expect(model.statistics[.workUnits] > 0)
}

@Test func previewModelFollowsRendererOptions() throws {
    let value = try JSONParser().parse(##"{"c":"#fff","t":"**b**","rgb":{"r":255,"g":0,"b":0}}"##)
    // The syntax layout runs no preview pipeline, here as in the renderer.
    let syntax = try JSONHTMLPreviewModel(value, options: .init(layout: .syntax))
    #expect(syntax.values.allSatisfy { $0.content == .literal })
    // Hints apply: a literal hint suppresses inference, a color hint derives channels,
    // and a missing path is a diagnostic, not a failure.
    var options = JSONHTMLRenderingOptions()
    options.previewHints = [
        .init(path: [.key("c")], kind: .literal),
        .init(path: [.key("rgb")], kind: .color(units: .integer8, order: .rgb)),
        .init(path: [.key("missing")], kind: .inlineText),
    ]
    let hinted = try JSONHTMLPreviewModel(value, options: options)
    #expect(hinted.values[1].content == .literal)
    guard case .color(let derived) = hinted.values[3].content else {
        Issue.record("expected derived color"); return
    }
    #expect(derived.isDerived && derived.red == 255 && derived.green == 0 && derived.alpha == 1)
    #expect(hinted.issues.map(\.path) == [[.key("missing")]])
    // The renderer reports the same diagnostics for the same options.
    let report = try JSONHTMLRenderer(options: options).renderWithReport(value)
    #expect(report.statistics.previewIssues == UInt64(hinted.issues.count))
}

@Test func previewModelKeepsLinksInertUnlessActivated() throws {
    let value: JSON = .string("see [docs](https://example.com/x)")
    let inert = try JSONHTMLPreviewModel(value)
    #expect(
        inert.values[0].content
            == .inlineText([.text("see "), .link(destination: "https://example.com/x", isActive: false, label: [.text("docs")])]))
    var options = JSONHTMLRenderingOptions()
    options.linkActivation = .httpAndHTTPS
    let active = try JSONHTMLPreviewModel(value, options: options)
    #expect(
        active.values[0].content
            == .inlineText([.text("see "), .link(destination: "https://example.com/x", isActive: true, label: [.text("docs")])]))
}

@Test func previewModelHonorsCoreLimits() throws {
    let value: JSON = .array(Array(repeating: .string("**x**"), count: 64))
    var core = JSONLimits.balanced
    core[.workUnits] = 50
    var options = JSONHTMLRenderingOptions()
    options.limits = .init(core: core)
    #expect(throws: (any Error).self) { try JSONHTMLPreviewModel(value, options: options) }
}
