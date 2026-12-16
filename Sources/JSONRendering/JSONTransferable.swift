// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
import CoreTransferable
import Foundation
import JSON
import UniformTypeIdentifiers

// `JSON` itself conforms in the core product (native JSON and UTF-8 text).

/// `UTType.markdown` is new in the 27 releases; earlier systems resolve the same
/// system-declared identifier. Unknown identifiers fall back to UTF-8 text.
private let jsonMarkdownContentType: UTType = {
    if #available(macOS 27.0, iOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *) { return .markdown }
    return UTType("net.daringfireball.markdown") ?? .utf8PlainText
}()

extension JSONExportDocument: Transferable {
    /// Export-only prepared bytes; per-item conditions omit hidden or absent artifacts.
    ///
    /// No transfer closure renders or changes the document. Static type discovery
    /// describes possible representations; instance discovery respects selection.
    /// Provider-level filenames use the first advertised format when the SDK
    /// consults metadata belonging to a hidden representation.
    public static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.transferData(for: .json) }
            .exportingCondition { $0.advertisedFormats.contains(.json) }
            .suggestedFileName { $0.transferFilename(for: .json) }
        DataRepresentation(exportedContentType: .html) { try $0.transferData(for: .html) }
            .exportingCondition { $0.advertisedFormats.contains(.html) }
            .suggestedFileName { $0.transferFilename(for: .html) }
        DataRepresentation(exportedContentType: .rtf) { try $0.transferData(for: .rtf) }
            .exportingCondition { $0.advertisedFormats.contains(.rtf) }
            .suggestedFileName { $0.transferFilename(for: .rtf) }
        DataRepresentation(exportedContentType: .utf8PlainText) { try $0.transferData(for: .plainText) }
            .exportingCondition { $0.advertisedFormats.contains(.plainText) }
            .suggestedFileName { $0.transferFilename(for: .plainText) }
        DataRepresentation(exportedContentType: jsonMarkdownContentType) { try $0.transferData(for: .markdown) }
            .exportingCondition { $0.advertisedFormats.contains(.markdown) }
            .suggestedFileName { $0.transferFilename(for: .markdown) }
        DataRepresentation(exportedContentType: .pdf) { try $0.transferData(for: .pdf) }
            .exportingCondition { $0.advertisedFormats.contains(.pdf) }
            .suggestedFileName { $0.transferFilename(for: .pdf) }
    }

    // NSItemProvider collects a single suggested name before selecting its data
    // representation. Its filename visitor can inspect a hidden first candidate.
    // Keep typed exports format-specific while that hidden metadata points to
    // the actual advertised preference, never an unavailable JSON representation.
    private func transferFilename(for format: JSONExportFormat) -> String? {
        let preferred = advertisedFormats.contains(format) ? format :
            [JSONExportFormat.json, .html, .rtf, .plainText, .markdown, .pdf]
                .first { advertisedFormats.contains($0) }
        guard let preferred else { return nil }
        return filenameStem + "." + preferred.filenameExtension
    }
}
#endif
