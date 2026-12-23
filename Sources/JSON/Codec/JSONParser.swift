// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// An immutable strict UTF-8 parser with invocation-owned state.
///
/// Each call accepts exactly one root, trailing JSON whitespace and EOF. With
/// ``JSONParsingOptions/syntax`` set to ``JSONSyntax/jsonc``, comments count as
/// whitespace and one trailing comma may close an array or object. Duplicate
/// decoded keys, BOMs, malformed UTF-8 and unpaired surrogate escapes fail. Calls may
/// run concurrently; limits and cancellation apply to the work owned by each call.
public struct JSONParser: Sendable {
    /// The immutable configuration used to create each invocation.
    public let options: JSONParsingOptions
    /// Creates an immutable parser facade. Limits are checked when parsing begins.
    ///
    /// - Parameters:
    ///   - options: The value configuration used by this facade or operation.
    public init(options: JSONParsingOptions = .init()) { self.options = options }
    /// Parses exactly one strict UTF-8 JSON document.
    ///
    /// - Returns: The admitted root after trailing whitespace and EOF.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - text: The encoded input text to admit.
    public func parse(_ text: String) throws(JSONFailure) -> JSON { try JSONFailure.typed { try copyAndParse(text.utf8) } }
    /// Parses exactly one strict UTF-8 JSON document.
    ///
    /// - Returns: The admitted root after trailing whitespace and EOF.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - data: The owned input bytes supplied by the caller.
    public func parse(_ data: Data) throws(JSONFailure) -> JSON { try JSONFailure.typed { try copyAndParse(data) } }
    /// Parses exactly one strict UTF-8 JSON document from any byte collection, such
    /// as an `ArraySlice<UInt8>`, a `String.UTF8View` or a server body's byte view.
    ///
    /// The bytes are admitted against `inputBytes` and copied once.
    /// - Returns: The admitted root after trailing whitespace and EOF.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    public func parse<Bytes: Collection>(_ bytes: Bytes) throws(JSONFailure) -> JSON where Bytes.Element == UInt8 {
        try JSONFailure.typed {
            try copyAndParse(bytes)
        }
    }
    /// Parses a byte collection and records the successful operation's counts.
    ///
    /// - Returns: The admitted root after trailing whitespace and EOF.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func parse<Bytes: Collection>(_ bytes: Bytes, statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSON where Bytes.Element == UInt8 {
        try JSONFailure.typed {
            let report = try copyAndParseWithReport(bytes)
            statistics = report.statistics
            return report.result
        }
    }
    /// Parses text and reports the successful operation, including the UTF-8 copy.
    /// - Parameter text: The encoded input text to admit.
    /// - Returns: The complete strict root and cumulative parsing statistics.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    /// - Parameter statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func parseText(_ text: String, statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSON {
        try JSONFailure.typed {
            let report = try parseTextReport(text)
            statistics = report.statistics
            return report.result
        }
    }
    /// Parses text and reports the successful operation, including the UTF-8 copy.
    /// - Parameter text: The encoded input text to admit.
    /// - Returns: The complete strict root and cumulative parsing statistics.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    package func parseTextReport(_ text: String) throws -> JSONOperationReport<JSON> {
        try copyAndParseWithReport(text.utf8)
    }
    /// Parses owned Data and reports the successful operation, including its byte copy.
    /// - Parameter data: The input bytes supplied by the caller.
    /// - Returns: The complete strict root and cumulative parsing statistics.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    /// - Parameter statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func parseData(_ data: Data, statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSON {
        try JSONFailure.typed {
            let report = try parseDataReport(data)
            statistics = report.statistics
            return report.result
        }
    }
    /// Parses owned Data and reports the successful operation, including its byte copy.
    /// - Parameter data: The input bytes supplied by the caller.
    /// - Returns: The complete strict root and cumulative parsing statistics.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report on failure.
    package func parseDataReport(_ data: Data) throws -> JSONOperationReport<JSON> {
        try copyAndParseWithReport(data)
    }
    private func copyAndParse<C: Collection>(_ input: C) throws -> JSON where C.Element == UInt8 {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .parsing)
        return try copyAndParse(input, meter: &meter)
    }
    private func copyAndParseWithReport<C: Collection>(_ input: C) throws -> JSONOperationReport<JSON> where C.Element == UInt8 {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .parsing)
        let result = try copyAndParse(input, meter: &meter)
        return .init(result: result, statistics: meter.statistics())
    }
    private func copyAndParse<C: Collection>(_ input: C, meter: inout JSONWorkMeter) throws -> JSON where C.Element == UInt8 {
        // Admit the whole input before copying it once in bulk.
        let count = UInt64(input.count)
        try meter.require(.inputBytes, count); try meter.work(count); try meter.retain(count)
        let bytes = [UInt8](input)
        return try parse(bytes, meter: &meter)
    }
    /// Parses exactly one strict UTF-8 JSON document.
    ///
    /// - Returns: The admitted root after trailing whitespace and EOF.
    /// - Throws: `JSONFailure` for syntax, admission or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    public func parse(_ bytes: [UInt8]) throws(JSONFailure) -> JSON { try JSONFailure.typed { try parseReport(bytes).result } }
    /// Parses owned UTF-8 bytes and returns successful parsing accounting.
    ///
    /// - Returns: A certified root and versioned charged counts.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report exists on failure.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func parse(_ bytes: [UInt8], statistics: inout JSONOperationStatistics) throws(JSONFailure) -> JSON {
        try JSONFailure.typed {
            let report = try parseReport(bytes)
            statistics = report.statistics
            return report.result
        }
    }
    /// Parses owned UTF-8 bytes and returns successful parsing accounting.
    ///
    /// - Returns: A certified root and versioned charged counts.
    /// - Throws: Syntax, resource or configuration failure, or cancellation; no report exists on failure.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    package func parseReport(_ bytes: [UInt8]) throws -> JSONOperationReport<JSON> {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .parsing)
        let value = try parse(bytes, meter: &meter)
        return .init(result: value, statistics: meter.statistics())
    }
    package func parse(_ bytes: [UInt8], meter: inout JSONWorkMeter) throws -> JSON {
        try JSONBufferParser(bytes, syntax: options.syntax, interoperability: options.interoperability, sink: JSONValueSink()).parse(meter: &meter)
    }
    /// The byte-at-a-time grammar the streaming adapters use; the differential tests
    /// hold `JSONBufferParser` to its results and failures.
    package func parseWithTokenMachine(_ bytes: [UInt8], meter: inout JSONWorkMeter) throws -> JSON {
        try meter.require(.inputBytes, UInt64(bytes.count))
        var machine = JSONTokenMachine(syntax: options.syntax, interoperability: options.interoperability), assembler = JSONValueAssembler(), index = 0
        var result: JSON?
        while index < bytes.count {
            if let event = try machine.next(in: bytes, index: &index, meter: &meter),
               let value = try assembler.consume(event, meter: &meter) { result = value }
        }
        while machine.state != .finished {
            if let event = try machine.finish(meter: &meter), let value = try assembler.consume(event, meter: &meter) { result = value }
        }
        guard let result else { throw JSONFailure(.syntax, code: .unexpectedEOF) }
        return result
    }
}
