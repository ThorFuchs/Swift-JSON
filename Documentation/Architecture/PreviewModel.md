# Preview model for native viewers

Status: admitted by the maintainer on 2026-12-14 (native JSON viewer workstream).

## Problem

The structured HTML layout classifies values (sRGB colors, admitted PNG/JPEG
rasters, inline formatting, mini-math) in a package-private plan
(`JSONHTMLPreviewPlan`). A native viewer, such as the JSONDocs SwiftUI app, could
only show that work through a web view.

## Decision

Add one additive public entry point to JSONRendering, `JSONHTMLPreviewModel`, that
runs the existing plan and copies its result into public, `Sendable`, `Equatable`
values: `JSONHTMLValuePreview`, `JSONHTMLPreviewColor`, `JSONHTMLPreviewImage`,
`JSONHTMLInlineNode`, `JSONHTMLMathExpression` and `JSONHTMLPreviewDiagnostic`.

- One classification path: the renderer and the model call the same
  `JSONHTMLPreviewPlan.make`, with the same options and the same `.syntax` override.
- One finite invocation ledger (`JSONWorkMeter` over `options.limits.core`) covers
  planning and the public copy; every copy loop charges work and observes cancellation.
- No new product, target or dependency; JSONRendering still depends on JSON only, and
  the model is portable (Linux and WASI).
- Rendering output and existing public declarations are unchanged.

## API graph guard

The 1.x additive public-graph guards were retired for 2.0 (#180), which changes
the public API on purpose. The preview model is covered by `JSONRenderingTests`.

## Not included

No SwiftUI or AppKit code, no raster decoding, no MathML layout and no
JSONInspection coupling. Pairing previews with values is by preorder; a viewer may
combine it with JSONInspection snapshots or its own traversal.
