# ``JSONRendering``

Exact JSON as structured forms/cards or highlighted syntax in a standalone HTML document.

``JSONHTMLRenderer`` defaults to interactive structured inspection in 1.6.0.
Object fields, indexed arrays, scalar previews and native disclosures retain
insertion order, decoded Unicode scalar identity and exact numeric lexemes. An
explicit syntax layout uses the shared strict writer's token cursor. Generated
markup is owned and allowlisted; arbitrary input is escaped, never trusted as HTML.

Inspection prefixes are labelled, and full originals/source remain accessible
without JavaScript. Finite color, declared raster, inline formatting and atomic
mini-math previews preserve unsupported spans literally. Exact JSON/Pointer copy,
downloads and complete printing use native prepared bytes. See <doc:StructuredPreviews>.
These structured previews extend the renderer released in 1.3.0. Select the syntax
layout explicitly when upgrading an application that needs syntax-first output.

A static difference page shows two exact values as one combined tree with
added, removed and changed markers, a linked change list and the RFC 6902 patch
as a download. See <doc:DifferenceRendering>.

Native JSON transfer and immutable prepared JSON/text/Markdown/static HTML,
opt-in styled RTF and explicit main-actor PDF preparation are available since
1.3.0. PDF consumes prepared static HTML; typed caller annotations attach to exact
values or explicitly missing targets at their nearest existing parent. Coherent
JSONDocument input adds original byte spans. See <doc:PreparedExport> for format
selection, native text fidelity and finite capacities.

Every call owns one cumulative finite core budget through admission, token
formatting, escaping, fixed assets and metadata emission and final Data or String copying. The
HTML-specific capacities are additional inclusive ceilings. They do not promise
browser heap, browser instruction quotas, process RSS or printing behavior.

## Choose the output intent

| Intent | Existing authority |
| --- | --- |
| Explore and copy exact values | <doc:StructuredPreviews> / <doc:InteractiveRendering> |
| Script-free formatted output | <doc:FormattedRendering> |
| Compare two exact values | <doc:DifferenceRendering> |
| Locate diagnostics on a source | <doc:DiagnosticAnnotations> |
| Transfer immutable native artifacts | <doc:PreparedExport> |
| Prepare PDF on a supported Apple host | <doc:PDFPreparation> |
| Show the same previews in a native view | <doc:NativePreviews> |

The base initializer is interactive. Choose formatted explicitly; screen preview
and complete print policies are separate. A rendering report measures owned work,
not browser execution, browser memory or a PDF receiver's behavior. Native Apple
transfer and PDF availability are not implied by portable HTML support.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Guide

- <doc:StructuredPreviews>
- <doc:FormattedRendering>
- <doc:InteractiveRendering>
- <doc:DifferenceRendering>
- <doc:DiagnosticAnnotations>
- <doc:PreparedExport>
- <doc:PDFPreparation>
- <doc:NativePreviews>

### Rendering

- ``JSONHTMLRenderer``
- ``JSONHTMLRenderingOptions``
- ``JSONHTMLTheme``
- ``JSONHTMLPresentation``
- ``JSONHTMLAnnotation``

### Native previews

- ``JSONHTMLPreviewModel``
- ``JSONHTMLValuePreview``
- ``JSONHTMLPreviewColor``
- ``JSONHTMLPreviewImage``
- ``JSONHTMLInlineNode``
- ``JSONHTMLMathExpression``
- ``JSONHTMLPreviewDiagnostic``

### Limits and reports

- ``JSONHTMLLimits``
- ``JSONHTMLRenderReport``
- ``JSONHTMLStatistics``
- ``JSONHTMLResourceMetric``
- ``JSONHTMLFailure``

### Prepared native export

- ``JSONExportDocument``
- ``JSONExportOptions``
- ``JSONExportFormat``
- ``JSONExportLimits``
- ``JSONExportReport``
- ``JSONExportResourceMetric``
- ``JSONExportFailure``

### Explicit Apple PDF preparation

- ``JSONPDFOptions``
- ``JSONPDFLimits``
- ``JSONPDFPaper``
- ``JSONPDFLayout``
- ``JSONPDFPreparationReport``
- ``JSONPDFResourceMetric``
- ``JSONPDFFailure``

### Explicit rendering presets

- <doc:RenderingPresets>
