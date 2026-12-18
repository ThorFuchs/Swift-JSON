// SPDX-License-Identifier: Apache-2.0
import JSON

/// Successful counts from one complete HTML rendering invocation.
public struct JSONHTMLStatistics: Sendable, Equatable {
    /// Shared admission, token formatting, escaping, assets and final-copy accounting.
    public let operation: JSONOperationStatistics
    /// Number of JSON values actually emitted; keys are excluded.
    public let renderedJSONNodes: UInt64
    /// Conservative DOM node upper bound, not measured browser allocation or heap.
    public let domNodeUpperBound: UInt64
    /// Complete document bytes; final result copies do not add output bytes.
    public let documentBytes: UInt64
    /// Emitted container outline entries; zero in formatted mode or when disabled.
    public let outlineEntries: UInt64
    /// Emitted Base64 metadata bytes; distinct from complete document and raw copy bytes.
    public let metadataBytes: UInt64
    /// Raw exact JSON bytes embedded for exact download/copy; zero in legacy static syntax.
    public let copyJSONBytes: UInt64
    /// Accepted caller-supplied diagnostics; zero does not assert schema validity.
    public let annotations: UInt64
    /// Whether at least one inspection prefix is shorter than its original source.
    public let hasShortenedStrings: Bool
    /// Bounded preview diagnostics; these are not schema-validation verdicts.
    public let previewIssues: UInt64
    /// Unique header-admitted raster previews, counted once across source/print copies.
    public let imagePreviews: UInt64
    /// Logical admitted raster bytes, not browser decoding or process RSS.
    public let decodedImageBytes: UInt64
    /// Creates empty statistics, to pass as the `statistics:` argument of a render call.
    public init() {
        self.init(operation: .init(), nodes: 0, dom: 0, bytes: 0, outline: 0, metadata: 0, copyBytes: 0, annotations: 0)
    }
    package init(operation: JSONOperationStatistics, nodes: UInt64, dom: UInt64, bytes: UInt64, outline: UInt64, metadata: UInt64, copyBytes: UInt64, annotations: UInt64, shortened: Bool = false, previewIssues: UInt64 = 0, imagePreviews: UInt64 = 0, imageBytes: UInt64 = 0) {
        self.operation = operation; renderedJSONNodes = nodes
        domNodeUpperBound = dom; documentBytes = bytes
        outlineEntries = outline; metadataBytes = metadata; copyJSONBytes = copyBytes; self.annotations = annotations
        hasShortenedStrings = shortened; self.previewIssues = previewIssues; self.imagePreviews = imagePreviews; decodedImageBytes = imageBytes
    }
}

/// A complete result and its successful cumulative rendering statistics.
///
/// No partial result or successful report is returned after failure or cancellation.
public struct JSONHTMLRenderReport<Result> {
    /// Complete owned UTF-8 HTML bytes or text.
    public let result: Result
    /// Counts from the same invocation, including the owned final result copy.
    public let statistics: JSONHTMLStatistics
    package init(result: Result, statistics: JSONHTMLStatistics) {
        self.result = result; self.statistics = statistics
    }
}
extension JSONHTMLRenderReport: Sendable where Result: Sendable {}
extension JSONHTMLRenderReport {
    /// Runs one render call that takes a `statistics:` argument and pairs its result with them.
    ///
    /// ```swift
    /// let report = try JSONHTMLRenderReport.collecting { statistics in
    ///     try renderer.render(value, statistics: &statistics)
    /// }
    /// ```
    /// - Parameter operation: The render call; it receives the statistics to fill.
    /// - Throws: Whatever the render call throws; no report is produced on failure.
    public static func collecting(_ operation: (inout JSONHTMLStatistics) throws -> Result) rethrows -> Self {
        var statistics = JSONHTMLStatistics()
        let result = try operation(&statistics)
        return .init(result: result, statistics: statistics)
    }
}
