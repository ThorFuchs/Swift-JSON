// SPDX-License-Identifier: Apache-2.0
import JSON

/// The structured preview classification behind ``JSONHTMLRenderer``, without HTML.
///
/// Native viewers (for example a SwiftUI app) use this model to show the same color
/// swatches, admitted raster images, inline formatting and mini-math that the structured
/// HTML layout shows, without a web view. Classification runs the renderer's own
/// preview pipeline with the same ``JSONHTMLRenderingOptions``: hints, policy ceilings,
/// link activation and the core limits apply unchanged, so the HTML page and a native
/// view built from one value and one set of options agree on every node.
///
/// ``values`` lists one entry per JSON value in preorder: a value, then its object
/// members in insertion order or its array elements in index order, each followed by
/// its own descendants. Keys are not values and get no entry.
public struct JSONHTMLPreviewModel: Sendable {
    /// One classification per JSON value, in preorder.
    public let values: [JSONHTMLValuePreview]
    /// Bounded preview diagnostics; these are not schema-validation verdicts.
    public let issues: [JSONHTMLPreviewDiagnostic]
    /// Whether at least one inspection prefix is shorter than its original string.
    public let hasShortenedStrings: Bool
    /// Cumulative accounting of the classification invocation.
    public let statistics: JSONOperationStatistics

    /// Classifies every value of `value` with one finite invocation budget.
    ///
    /// The explicit ``JSONHTMLLayout/syntax`` layout runs no preview pipeline in the
    /// renderer, so it classifies every value as ``JSONHTMLValuePreview/Content/literal``
    /// here too.
    /// - Parameters:
    ///   - value: Exact JSON root.
    ///   - options: The options a matching ``JSONHTMLRenderer`` would use.
    /// - Returns: The complete preorder classification.
    /// - Throws: ``JSONHTMLFailure`` or a core resource/configuration failure, or cancellation.
    public init(_ value: JSON, options: JSONHTMLRenderingOptions = .init()) throws {
        var planning = options
        if options.layout == .syntax {
            planning.inlineFormatting = .off
            planning.colorPreviews = false
            planning.embeddedImagePreviews = false
            planning.previewHints = []
            planning.effectivePreviewHints = []
        }
        var meter = try JSONWorkMeter(limits: options.limits.core, domain: .writing)
        let plan = try JSONHTMLPreviewPlan.make(value, options: planning, meter: &meter)
        var values: [JSONHTMLValuePreview] = []
        values.reserveCapacity(plan.nodes.count)
        for node in plan.nodes {
            try meter.work()
            values.append(try JSONHTMLValuePreview(node, meter: &meter))
        }
        var issues: [JSONHTMLPreviewDiagnostic] = []
        issues.reserveCapacity(plan.issues.count)
        for issue in plan.issues {
            try meter.work()
            issues.append(.init(path: issue.path, message: issue.message))
        }
        try meter.checkpoint()
        self.values = values
        self.issues = issues
        self.hasShortenedStrings = plan.shortened
        self.statistics = meter.statistics()
    }
}

/// A bounded preview diagnostic at an exact typed location.
public struct JSONHTMLPreviewDiagnostic: Sendable, Equatable {
    /// The declared or inferred location; it may name a missing value.
    public let path: [JSONLocationComponent]
    /// Human-readable English explanation; the original value is always retained.
    public let message: String
}

/// The preview classification of one JSON value.
public struct JSONHTMLValuePreview: Sendable, Equatable {
    /// What a viewer can show in place of, or beside, the literal value.
    public enum Content: Sendable, Equatable {
        /// No preview: show the value itself.
        case literal
        /// A complete sRGB color from a string or from declared numeric channels.
        case color(JSONHTMLPreviewColor)
        /// An admitted PNG or JPEG raster with a checked header.
        case image(JSONHTMLPreviewImage)
        /// A string in the small inline dialect that contained at least one formatted span.
        case inlineText([JSONHTMLInlineNode])
    }

    /// The classification.
    public let content: Content
    /// The bounded inspection prefix of a string value; `nil` for other kinds.
    ///
    /// Control and format scalars are kept as they are; the HTML renderer shows them
    /// as visible escapes, and native viewers should do the same.
    public let inspectionPrefix: String?
    /// Whether ``inspectionPrefix`` is shorter than the original string.
    public let isShortened: Bool

    init(_ node: JSONHTMLNodePreview, meter: inout JSONWorkMeter) throws {
        inspectionPrefix = node.prefix?.source
        isShortened = node.prefix?.shortened ?? false
        switch node.primary {
        case .literal: content = .literal
        case .color(let c):
            content = .color(.init(red: c.r, green: c.g, blue: c.b, alpha: c.a, isDerived: c.derived))
        case .image(let raster): content = .image(.init(raster))
        case .inline(let plan): content = .inlineText(try JSONHTMLInlineNode.nodes(plan, meter: &meter))
        }
    }
}

/// An sRGB color preview.
public struct JSONHTMLPreviewColor: Sendable, Equatable {
    /// Red channel, 0...255.
    public let red: UInt8
    /// Green channel, 0...255.
    public let green: UInt8
    /// Blue channel, 0...255.
    public let blue: UInt8
    /// Opacity, 0...1.
    public let alpha: Double
    /// Whether the channels were derived from declared numeric fields rather than a color string.
    public let isDerived: Bool
}

/// An admitted embedded raster image.
///
/// Admission checks the declared media type, the native header, the geometry and the
/// policy ceilings; it is not a full codec, so decoding can still fail in the viewer.
public struct JSONHTMLPreviewImage: Sendable, Equatable {
    /// PNG or JPEG.
    public let mediaType: JSONHTMLRasterMediaType
    /// The complete encoded image bytes.
    public let bytes: [UInt8]
    /// Width in pixels from the header.
    public let width: UInt32
    /// Height in pixels from the header.
    public let height: UInt32
    /// Whether a JPEG is progressive.
    public let isProgressive: Bool

    init(_ raster: JSONHTMLRaster) {
        mediaType = raster.type
        bytes = raster.bytes
        width = raster.width
        height = raster.height
        isProgressive = raster.progressive
    }
}

/// One node of a formatted inline string.
public indirect enum JSONHTMLInlineNode: Sendable, Equatable {
    /// Literal text, with backslash escapes already resolved.
    case text(String)
    /// Strong emphasis (`**…**`).
    case strong([JSONHTMLInlineNode])
    /// Emphasis (`*…*`).
    case emphasis([JSONHTMLInlineNode])
    /// A link. `isActive` is true only when ``JSONHTMLLinkActivation/httpAndHTTPS`` is
    /// selected and the absolute destination passed validation; otherwise show it inert.
    case link(destination: String, isActive: Bool, label: [JSONHTMLInlineNode])
    /// An admitted embedded `data:` image with its alternative text.
    case image(JSONHTMLPreviewImage, alternative: String)
    /// An image reference that is never loaded.
    case imageReference(alternative: String, destination: String)
    /// An atomic mini-math expression.
    case math(JSONHTMLMathExpression)

    static func nodes(_ plan: JSONHTMLInlinePlan, meter: inout JSONWorkMeter) throws -> [Self] {
        try nodes(plan.tokens, source: plan.source, meter: &meter)
    }

    private static func nodes(
        _ tokens: [JSONHTMLInlineToken], source: [Unicode.Scalar], meter: inout JSONWorkMeter
    ) throws -> [Self] {
        // Open/close tokens are balanced by the scanner; frames rebuild the nesting.
        var frames: [(tag: String, children: [Self])] = [("", [])]
        var text = String.UnicodeScalarView()
        func flush() {
            guard !text.isEmpty else { return }
            frames[frames.count - 1].children.append(.text(String(text)))
            text = String.UnicodeScalarView()
        }
        for token in tokens {
            try meter.work()
            switch token {
            case .text(let range):
                for i in range {
                    try meter.work()
                    text.append(source[i])
                }
            case .escaped(let i): text.append(source[i])
            case .open(let tag):
                flush()
                frames.append((tag, []))
            case .close:
                flush()
                guard frames.count > 1 else { throw JSONHTMLFailure.invalidConfiguration }
                let frame = frames.removeLast()
                frames[frames.count - 1].children.append(
                    frame.tag == "strong" ? .strong(frame.children) : .emphasis(frame.children))
            case .math(let tree):
                flush()
                frames[frames.count - 1].children.append(.math(try .init(tree, meter: &meter)))
            case .link(let destination, let label, let active):
                flush()
                let children = try nodes(label, source: source, meter: &meter)
                frames[frames.count - 1].children.append(
                    .link(destination: destination, isActive: active, label: children))
            case .image(let raster, let alt):
                flush()
                frames[frames.count - 1].children.append(.image(.init(raster), alternative: alt))
            case .imageReference(let alt, let destination):
                flush()
                frames[frames.count - 1].children.append(
                    .imageReference(alternative: alt, destination: destination))
            }
        }
        flush()
        guard frames.count == 1 else { throw JSONHTMLFailure.invalidConfiguration }
        return frames[0].children
    }
}

/// A mini-math expression, structured like the MathML Core subset the renderer emits.
public indirect enum JSONHTMLMathExpression: Sendable, Equatable {
    /// An identifier (`mi`), such as `x`.
    case identifier(String)
    /// A number (`mn`).
    case number(String)
    /// An operator (`mo`), such as `+`.
    case `operator`(String)
    /// A horizontal row (`mrow`).
    case row([JSONHTMLMathExpression])
    /// A square root (`msqrt`).
    case squareRoot(JSONHTMLMathExpression)
    /// A superscript (`msup`).
    case superscript(base: JSONHTMLMathExpression, superscript: JSONHTMLMathExpression)
    /// A subscript (`msub`).
    case `subscript`(base: JSONHTMLMathExpression, subscript: JSONHTMLMathExpression)
    /// Both scripts (`msubsup`).
    case subSuperscript(
        base: JSONHTMLMathExpression, subscript: JSONHTMLMathExpression,
        superscript: JSONHTMLMathExpression)
    /// A fraction (`mfrac`).
    case fraction(numerator: JSONHTMLMathExpression, denominator: JSONHTMLMathExpression)

    init(_ tree: JSONHTMLMathTree, meter: inout JSONWorkMeter) throws {
        // Children always precede their parent, so one forward pass builds every node.
        var built: [Self] = []
        built.reserveCapacity(tree.nodes.count)
        for (i, node) in tree.nodes.enumerated() {
            try meter.work()
            guard node.children.allSatisfy({ $0 >= 0 && $0 < i }) else {
                throw JSONHTMLFailure.invalidConfiguration
            }
            let c = node.children.map { built[$0] }
            let expression: Self
            switch (node.tag, c.count) {
            case ("mi", 0): expression = .identifier(node.text)
            case ("mn", 0): expression = .number(node.text)
            case ("mo", 0): expression = .operator(node.text)
            case ("mrow", _): expression = .row(c)
            case ("msqrt", 1): expression = .squareRoot(c[0])
            case ("msup", 2): expression = .superscript(base: c[0], superscript: c[1])
            case ("msub", 2): expression = .subscript(base: c[0], subscript: c[1])
            case ("mfrac", 2): expression = .fraction(numerator: c[0], denominator: c[1])
            case ("msubsup", 3):
                expression = .subSuperscript(base: c[0], subscript: c[1], superscript: c[2])
            default: throw JSONHTMLFailure.invalidConfiguration
            }
            built.append(expression)
        }
        guard built.indices.contains(tree.root) else { throw JSONHTMLFailure.invalidConfiguration }
        self = built[tree.root]
    }
}
