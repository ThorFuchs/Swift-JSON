# Native previews

Show the structured layout's previews in a native view instead of a web view.

``JSONHTMLPreviewModel`` runs the same preview pipeline as ``JSONHTMLRenderer`` and
returns its classification as typed values instead of HTML: one
``JSONHTMLValuePreview`` per JSON value, in preorder.

```swift
import JSON
import JSONRendering

let value = try JSONParser().parse(#"{"accent":"#336699","note":"**Hello** $x_i^2$"}"#)
let model = try JSONHTMLPreviewModel(value)
for preview in model.values {
    switch preview.content {
    case .literal: break                 // show the value itself
    case .color(let color): _ = color    // draw a swatch
    case .image(let image): _ = image    // decode image.bytes natively
    case .inlineText(let nodes): _ = nodes // styled text and mini-math
    }
}
```

Pass the ``JSONHTMLRenderingOptions`` you would give the renderer. Preview hints,
``JSONHTMLPreviewPolicy`` ceilings, color/image/inline switches and
``JSONHTMLLinkActivation`` apply unchanged, so an HTML export and a native view of
the same value agree on every node. The explicit ``JSONHTMLLayout/syntax`` layout
classifies every value as literal, as it runs no preview pipeline.

Values are listed like this: a value, then its object members in insertion order
or its array elements in index order, each followed by its own descendants. Walk
the ``JSON`` value in the same order to pair each value with its preview.

Inline text arrives as ``JSONHTMLInlineNode`` trees: text, strong, emphasis, links
(inert unless activated and validated), admitted `data:` images, never-loaded image
references and ``JSONHTMLMathExpression`` trees that mirror the emitted MathML Core
subset. Images are admitted by header and policy, not decoded; a native decoder can
still reject them. ``JSONHTMLPreviewDiagnostic`` values are bounded preview issues,
not schema verdicts.

The whole classification is one invocation with the options' core limits;
exhaustion or cancellation throws and returns no partial model.
