// SPDX-License-Identifier: Apache-2.0
import JSON
/// A strict pull reader for LF or CRLF delimited JSON records.
///
/// Blank and malformed records fail without recovery. A valid final record may omit
/// the final LF. Errors report absolute bytes and one-based physical record positions.
public struct NDJSONValueSequence<Source: AsyncSequence>: AsyncSequence where Source.Element: JSONByteBlock {
    /// The event or complete value yielded by this sequence, as declared below.
    public typealias Element = JSON
    let source: Source
    let options: NDJSONOptions
    /// Wraps a caller-owned source for strict physical records; no malformed-record recovery occurs.
    ///
    /// - Parameters:
    ///   - source: The caller-owned asynchronous source of owned UTF-8 chunks.
    ///   - options: The value configuration used by this facade or operation.
    public init(_ source: Source, options: NDJSONOptions = .init()) { self.source = source; self.options = options }
    /// Collects a fresh strict NDJSON sequence through EOF, with no successful prefix on failure.
    /// The caller must supply a finite inclusive result count; the existing array-item
    /// ceiling and cumulative retained-byte/stream-work limits also apply. Previous
    /// record reservations remain charged until handoff, conservatively including
    /// parser residue. The caller-owned source may already have been pulled on failure.
    /// - Parameter maximumCount: Inclusive staged result ceiling below `Int.max`; zero permits only empty input.
    /// - Returns: Complete records and statistics from the same iterator ledger.
    /// - Throws: Source, syntax, configuration, resource failure or cancellation.
    public func collectComplete(maximumCount: UInt64) async throws -> JSONOperationReport<[JSON]> {
        try JSONFailure.checkCancellation()
        guard maximumCount < UInt64(Int.max) else { throw JSONFailure(.configuration, code: .invalidLimits) }
        let driver = try NDJSONDriver(upstream: source.makeAsyncIterator(), options: options)
        var values: [JSON] = []
        while let value = try await driver.next() {
            try driver.input.stageCollectedValue(count: values.count, maximumCount: maximumCount)
            values.append(value)
        }
        try driver.input.meter.checkpoint()
        return .init(result: values, statistics: driver.input.meter.statistics())
    }
    /// Creates an independent iterator with exclusive mutable state and no prefetch task.
    public func makeAsyncIterator() -> Iterator { .init(source: source.makeAsyncIterator(), options: options) }
    /// Exclusive pull iterator; never call next concurrently.
    ///
    /// Each iterator owns its budget and parsing state. Conditional Sendable of the
    /// sequence does not make this mutable iterator safe for concurrent access.
    public struct Iterator: AsyncIteratorProtocol {
        private var source: Source.AsyncIterator?
        private let options: NDJSONOptions
        private var driver: NDJSONDriver<Source.AsyncIterator>?
        fileprivate init(source: Source.AsyncIterator, options: NDJSONOptions) { self.source = source; self.options = options }
        /// Pulls at most one result through exclusively owned iterator state.
        ///
        /// Continue until the certified boundary or nil required by the sequence contract.
        /// An error or cancellation makes an initialized iterator terminal and prevents later pulls.
        /// - Returns: The next event/value, or nil after termination.
        /// - Throws: Source, syntax or resource errors, or cancellation.
        public mutating func next() async throws -> JSON? { try await next(isolation: nil) }

        /// Pulls at most one result on the caller's actor, without an executor hop.
        ///
        /// - Parameter actor: The caller's isolation, passed on to the source.
        /// - Returns: The next result, or nil after termination.
        /// - Throws: Source, syntax or resource errors, or cancellation.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws -> JSON? {
            if driver == nil { driver = try NDJSONDriver(upstream: source!, options: options); source = nil }
            return try await driver!.next()
        }
    }
}
extension NDJSONValueSequence: Sendable where Source: Sendable {}
private final class NDJSONDriver<Upstream: AsyncIteratorProtocol> where Upstream.Element: JSONByteBlock {
    let input: JSONStreamInput<Upstream>
    var terminal = false, resetOnNext = false
    var offset: UInt64 = 0, record: UInt64 = 1
    let parser: JSONParser
    init(upstream: Upstream, options: NDJSONOptions) throws {
        input = try JSONStreamInput(upstream: upstream, limits: options.limits)
        parser = JSONParser(options: .init(limits: options.limits, interoperability: options.interoperability))
    }
    func next(isolation: isolated (any Actor)? = #isolation) async throws -> JSON? {
        guard !terminal else { return nil }
        var line: [UInt8] = []
        let start = offset
        do {
            try input.meter.checkpoint(); try input.meter.require(.pendingValues, 1)
            if resetOnNext { try input.resetRecord(); resetOnNext = false }
            while true {
                guard try await input.ensureBytes() else {
                    if line.isEmpty { terminal = true; return nil }
                    terminal = true; break
                }
                let byte = input.bytes[input.index]; input.index += 1; offset += 1
                try input.meter.work()
                if byte == 10 { break }
                try input.meter.require(.inputBytes, UInt64(line.count) + 1); try input.meter.retain(1); line.append(byte)
            }
            let value = try parser.parse(line, meter: &input.meter)
            try input.meter.charge(.totalRecords)
            record += 1; resetOnNext = !terminal
            return value
        } catch let failure as JSONFailure {
            terminal = true; input.failed = true
            let relative = failure.location?.byteOffset ?? 0
            throw JSONFailure(failure.category, code: failure.code,
                              location: .init(byteOffset: start + relative, line: record, column: relative + 1, record: record), resource: failure.resource)
        } catch { terminal = true; input.failed = true; throw error }
    }
}
