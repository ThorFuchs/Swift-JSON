// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
import CoreTransferable
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import UniformTypeIdentifiers

extension JSON: Transferable {
    /// Native JSON (import and export) and UTF-8 text (export).
    ///
    /// Drag and drop, copy and paste and `ShareLink` work with the core product
    /// alone. Both exports keep insertion order and the exact numeric spelling and
    /// use one tab per level, the same bytes as `JSONExportDocument`'s JSON and text
    /// artifacts with default options. Import is the strict parser under `.balanced`
    /// limits. For HTML, Markdown, RTF or PDF, prepare a `JSONExportDocument` with
    /// JSONRendering.
    public static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: .json) { value in
            try JSONWriter(options: transferWritingOptions).write(value)
        } importing: { data in
            try JSONParser(options: .init(limits: .balanced)).parse(data)
        }.suggestedFileName("JSON.json")
        DataRepresentation(exportedContentType: .utf8PlainText) { value in
            try JSONWriter(options: transferWritingOptions).write(value)
        }.suggestedFileName("JSON.txt")
    }

    private static var transferWritingOptions: JSONWritingOptions {
        .init(indentation: 1, numberStyle: .preserved, indentationUnit: .tabs)
    }
}
#endif
