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

`Scripts/preview_model_graph.py` pins the exact added symbol and relationship
population (`Documentation/Architecture/PreviewModelAdditions.json`, from the macOS
and Linux extractions, which agree) and then runs the retained DX-C03/C05, DX-C,
DX-B and DX-A chain on the rest of the graph, as the H01 candidate does; it runs before the H01 guard.

## Not included

No SwiftUI or AppKit code, no raster decoding, no MathML layout and no
JSONInspection coupling. Pairing previews with values is by preorder; a viewer may
combine it with JSONInspection snapshots or its own traversal.
