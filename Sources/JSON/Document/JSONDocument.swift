// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// An immutable value and optional coherent owned source snapshot.
///
/// Replacing the root discards source bytes and spans so stale locations cannot escape.
public struct JSONDocument: Sendable {
    /// The immutable root value associated with this document.
    public let root: JSON
    /// An optional caller-supplied source label, unrelated to network resolution.
    public let source: String?
    /// Owned original UTF-8 input when parsed with source mapping, otherwise nil.
    public let sourceBytes: Data?
    /// Optional bounded mapping from typed value paths to original source byte spans.
    public let sourceMap: JSONSourceMap?
    /// Creates a root-only document with no source label, bytes or mapping.
    ///
    /// - Parameters:
    ///   - root: The trusted root value; no source mapping is retained.
    public init(root: JSON) { self.root = root; source = nil; sourceBytes = nil; sourceMap = nil }
    package init(root: JSON, source: String?, bytes: Data, map: JSONSourceMap) {
        self.root = root; self.source = source; sourceBytes = bytes; sourceMap = map
    }
    /// Returns a root-only document, discarding source bytes, label and stale spans.
    ///
    /// - Parameters:
    ///   - root: The trusted root value; no source mapping is retained.
    public func replacingRoot(_ root: JSON) -> Self { Self(root: root) }
}

extension JSONParser {
    /// Parses a strict document while owning the input and bounded source mapping.
    ///
    /// - Returns: A coherent immutable root, source bytes and half-open spans.
    /// - Throws: Syntax, source-map, retention or work failure, or cancellation.
    ///
    /// - Parameters:
    ///   - data: The owned input bytes supplied by the caller.
    ///   - source: An optional diagnostic source label; no resource is fetched.
    public func parseDocument(_ data: Data, source: String? = nil) throws -> JSONDocument {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .parsing)
        return try copyAndParseDocument(data, source: source, meter: &meter)
    }
    /// Parses one strict document with coherent owned source mapping and accounting.
    /// - Parameters:
    ///   - data: The input bytes supplied by the caller.
    ///   - source: An optional diagnostic label; no resource is fetched.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: The document and cumulative parsing statistics, including label, map and copies.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    public func parseDocument(_ data: Data, source: String? = nil, statistics: inout JSONOperationStatistics) throws -> JSONDocument {
        let report = try parseDocumentReport(data, source: source)
        statistics = report.statistics
        return report.result
    }
    /// Parses one strict document with coherent owned source mapping and accounting.
    /// - Parameters:
    ///   - data: The input bytes supplied by the caller.
    ///   - source: An optional diagnostic label; no resource is fetched.
    /// - Returns: The document and cumulative parsing statistics, including label, map and copies.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    package func parseDocumentReport(_ data: Data, source: String? = nil) throws -> JSONOperationReport<JSONDocument> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .parsing)
        let result = try copyAndParseDocument(data, source: source, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    private func copyAndParseDocument(_ data: Data, source: String?, meter: inout JSONWorkMeter) throws -> JSONDocument {
        if let source { try JSONAdmission.text(source, meter: &meter, owned: true) }
        // Admit the whole input before copying it once in bulk, as `parse` does.
        let count = UInt64(data.count)
        try meter.require(.inputBytes, count); try meter.work(count); try meter.retain(count)
        return try parseDocument([UInt8](data), source: source, meter: &meter)
    }
    package func parseDocument(_ bytes: [UInt8], source: String?, meter: inout JSONWorkMeter) throws -> JSONDocument {
        let parsed = try JSONBufferParser(bytes, syntax: options.syntax, interoperability: options.interoperability, sink: JSONMappedValueSink()).parse(meter: &meter)
        try meter.work(UInt64(bytes.count)); try meter.retain(UInt64(bytes.count))
        return .init(root: parsed.root, source: source, bytes: Data(bytes), map: parsed.map)
    }
}
