// SPDX-License-Identifier: Apache-2.0
import JSON
/// A pull-driven root-array reader with provisional elements and final completion.
///
/// Each element has value quotas; outer-array depth and lifetime scan/work quotas
/// remain charged. Only `documentCompleted` certifies the enclosing document.
/// The framing option is ignored: this reader always requires one root array.
public struct JSONTopLevelArraySequence<Source: AsyncSequence>: AsyncSequence where Source.Element: JSONByteBlock {
    /// The event or complete value yielded by this sequence, as declared below.
    public typealias Element = JSONTopLevelArrayEvent
    let source: Source
    let options: JSONStreamingOptions
    /// Wraps a caller-owned source for one root array; framing is always single-document.
    ///
    /// - Parameters:
    ///   - source: The caller-owned asynchronous source of owned UTF-8 chunks.
    ///   - options: The value configuration used by this facade or operation.
    public init(_ source: Source, options: JSONStreamingOptions = .init()) { self.source = source; self.options = options }
    /// Collects a fresh root array only after the closing syntax and EOF are certified.
    /// A finite explicit count and the existing array-item ceiling bound staging;
    /// retained record reservations survive every reset on the one stream ledger.
    /// An error never returns a successful prefix, but cannot undo upstream pulls.
    /// - Parameter maximumCount: Inclusive staged element ceiling below `Int.max`; zero permits an empty array.
    /// - Returns: Complete ordered elements and cumulative iterator statistics.
    /// - Throws: Source, syntax, configuration, resource failure or cancellation.
    public func collectComplete(maximumCount: UInt64) async throws -> JSONOperationReport<[JSON]> {
        try JSONFailure.checkCancellation()
        guard maximumCount < UInt64(Int.max) else { throw JSONFailure(.configuration, code: .invalidLimits) }
        let driver = try JSONArrayStreamDriver(upstream: source.makeAsyncIterator(), options: options)
        var values: [JSON] = []
        while let event = try await driver.next() {
            switch event {
            case .element(_, let value):
                try driver.input.stageCollectedValue(count: values.count, maximumCount: maximumCount, outerFrames: 1)
                values.append(value)
            case .documentCompleted:
                try driver.input.meter.checkpoint()
                return .init(result: values, statistics: driver.input.meter.statistics())
            }
        }
        throw JSONFailure(.syntax, code: .unexpectedEOF)
    }
    /// Creates an independent iterator with exclusive mutable state and no prefetch task.
    public func makeAsyncIterator() -> Iterator { .init(source: source.makeAsyncIterator(), options: options) }
    /// Exclusive pull iterator; never call next concurrently.
    ///
    /// Each iterator owns its budget and parsing state. Conditional Sendable of the
    /// sequence does not make this mutable iterator safe for concurrent access.
    public struct Iterator: AsyncIteratorProtocol {
        private var source: Source.AsyncIterator?
        private let options: JSONStreamingOptions
        private var driver: JSONArrayStreamDriver<Source.AsyncIterator>?
        fileprivate init(source: Source.AsyncIterator, options: JSONStreamingOptions) { self.source = source; self.options = options }
        /// Pulls at most one result through exclusively owned iterator state.
        ///
        /// Continue until the certified boundary or nil required by the sequence contract.
        /// An error or cancellation makes an initialized iterator terminal and prevents later pulls.
        /// - Returns: The next event/value, or nil after termination.
        /// - Throws: Source, syntax or resource errors, or cancellation.
        public mutating func next() async throws -> Element? { try await next(isolation: nil) }

        /// Pulls at most one result on the caller's actor, without an executor hop.
        ///
        /// - Parameter actor: The caller's isolation, passed on to the source.
        /// - Returns: The next result, or nil after termination.
        /// - Throws: Source, syntax or resource errors, or cancellation.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws -> Element? {
            if driver == nil { driver = try JSONArrayStreamDriver(upstream: source!, options: options); source = nil }
            return try await driver!.next()
        }
    }
}
extension JSONTopLevelArraySequence: Sendable where Source: Sendable {}
final class JSONArrayStreamDriver<Upstream: AsyncIteratorProtocol> where Upstream.Element: JSONByteBlock {
    let input: JSONStreamInput<Upstream>
    var machine: JSONTokenMachine
    var assembler = JSONValueAssembler()
    var began = false, closed = false, terminal = false, resetOnNext = false
    private var elementStart: UInt64?
    init(upstream: Upstream, options: JSONStreamingOptions) throws {
        machine = JSONTokenMachine(topLevelArrayStreaming: true, syntax: options.syntax, interoperability: options.interoperability)
        input = try JSONStreamInput(upstream: upstream, limits: options.limits)
    }
    func next(isolation: isolated (any Actor)? = #isolation) async throws -> JSONTopLevelArrayEvent? {
        guard let event = try await nextLocated() else { return nil }
        switch event {
        case .element(let index, let value, _): return .element(index: index, value: value)
        case .documentCompleted(let summary): return .documentCompleted(summary)
        }
    }
    // Both facades share this one grammar and pull driver. Spans are absolute
    // token offsets from the machine, never counts of delivered chunks or text.
    func nextLocated(isolation: isolated (any Actor)? = #isolation) async throws -> JSONLocatedTopLevelArrayEvent? {
        guard !terminal else { return nil }
        do {
            try input.meter.checkpoint(); try input.meter.require(.pendingValues, 1)
            if resetOnNext { try input.resetRecord(outerFrames: 1); resetOnNext = false }
            while true {
                let event: JSONMachineEvent?
                if try await input.ensureBytes() { event = try machine.next(in: input.bytes, index: &input.index, meter: &input.meter) }
                else {
                    event = try machine.finish(meter: &input.meter)
                    if event == nil {
                        guard closed else { throw JSONFailure(.syntax, code: .unexpectedEOF) }
                        terminal = true
                        return .documentCompleted(.init(records: input.meter.used(.totalRecords), statistics: input.meter.statistics()))
                    }
                }
                guard let event else { continue }
                if !began {
                    guard case .startArray = event.kind else { throw JSONFailure(.syntax, code: .invalidSyntax) }
                    began = true; continue
                }
                // A closing outer array never enters the element assembler.
                if machine.hasCompleteRoot {
                    guard case .endArray = event.kind else { throw JSONFailure(.syntax, code: .invalidSyntax) }
                    closed = true; continue
                }
                if elementStart == nil { elementStart = event.start }
                if let value = try assembler.consume(event, meter: &input.meter) {
                    let index = input.meter.used(.totalRecords)
                    try input.meter.charge(.totalRecords); assembler = JSONValueAssembler(); resetOnNext = true
                    let span = JSONSourceSpan(start: elementStart!, end: event.end); elementStart = nil
                    return .element(index: index, value: value, sourceSpan: span)
                }
            }
        } catch { terminal = true; input.failed = true; assembler = JSONValueAssembler(); elementStart = nil; throw error }
    }
}
