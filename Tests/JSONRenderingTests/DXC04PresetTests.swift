// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONRendering

@Test func dxWaveStaticSyntaxPresetExactParity() throws {
    let root = try JSON.parse(#"{"value":"<script>evil()</script> https://example.test **bold**","n":9007199254740993}"#)
    var explicit = JSONHTMLRenderingOptions(layout: .syntax, presentation: .formatted, valueProfile: .complete,
                                            printValueProfile: .complete, title: "Exact", theme: .dark)
    explicit.inlineFormatting = .off; explicit.colorPreviews = false
    explicit.embeddedImagePreviews = false; explicit.linkActivation = .disabled
    let actual = try JSONHTMLRenderer(options: .staticSyntax(title: "Exact", theme: .dark)).renderStringWithReport(root)
    let expected = try JSONHTMLRenderer(options: explicit).renderStringWithReport(root)
    #expect(actual.result == expected.result && actual.statistics == expected.statistics)
    #expect(!actual.result.contains("<script"))
    #expect(actual.result.contains("9007199254740993"))
    #expect(actual.statistics.imagePreviews == 0)
}

@Test func dxWaveInteractivePresetExactParity() throws {
    let root: JSON = .string(String(repeating: "🦊", count: 800))
    let actual = try JSONHTMLRenderer(options: .interactiveInspection(title: "Inspect")).renderWithReport(root)
    let expected = try JSONHTMLRenderer(options: .init(title: "Inspect")).renderWithReport(root)
    #expect(actual.result == expected.result && actual.statistics == expected.statistics)
    #expect(actual.statistics.hasShortenedStrings)
}

@Test func dxWavePresetsKeepFinitePolicy() throws {
    var limits = JSONHTMLLimits(); limits.maxDocumentBytes = 0
    for options in [JSONHTMLRenderingOptions.staticSyntax(limits: limits), .interactiveInspection(limits: limits)] {
        #expect(options.limits.maxDocumentBytes == 0 && options.linkActivation == .disabled)
        #expect(options.previewHints.isEmpty && options.effectivePreviewHints.isEmpty && options.annotations.isEmpty)
        #expect(throws: JSONHTMLFailure.self) { _ = try JSONHTMLRenderer(options: options).render(.null) }
    }
}
