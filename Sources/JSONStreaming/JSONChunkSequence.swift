// SPDX-License-Identifier: Apache-2.0
import JSON
extension JSONAsyncWriter {
    /// The written document as a sequence of byte chunks, for response bodies that
    /// take an `AsyncSequence` (Vapor, Hummingbird, `URLSession` uploads).
    ///
    /// Nothing is written until iteration starts. Each chunk holds at most
    /// `chunkSize` bytes and is produced when the consumer asks for it, so at most
    /// one chunk is retained at a time. Each iterator writes the document anew.
    ///
    /// - Parameter value: The exact root to write as strict UTF-8 JSON.
    /// - Returns: A sequence of owned byte chunks.
    public func chunks(of value: JSON) -> JSONChunkSequence { .init(value: value, writer: self) }
}
/// The chunks of one written document; see ``JSONAsyncWriter/chunks(of:)``.
public struct JSONChunkSequence: AsyncSequence, Sendable {
    /// One chunk of at most `chunkSize` bytes.
    public typealias Element = [UInt8]
    let value: JSON
    let writer: JSONAsyncWriter
    /// Creates an iterator that writes the document as it is pulled.
    public func makeAsyncIterator() -> Iterator { .init(value: value, writer: writer) }
    /// Exclusive pull iterator; never call next concurrently.
    public struct Iterator: AsyncIteratorProtocol {
        private let state: JSONChunkWriterState
        fileprivate init(value: JSON, writer: JSONAsyncWriter) { state = .init(value: value, writer: writer) }
        /// Writes and returns the next chunk.
        ///
        /// - Returns: The next chunk, or nil after the last.
        /// - Throws: Resource or configuration failure, or cancellation; the iteration then ends.
        public mutating func next() async throws -> [UInt8]? { try state.next() }
        /// Writes and returns the next chunk on the caller's actor.
        ///
        /// - Parameter actor: The caller's isolation; writing does not suspend.
        /// - Returns: The next chunk, or nil after the last.
        /// - Throws: Resource or configuration failure, or cancellation; the iteration then ends.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws -> [UInt8]? { try state.next() }
    }
}
/// Iterator-owned writing state; the meter is not copyable.
private final class JSONChunkWriterState {
    let value: JSON
    let writer: JSONAsyncWriter
    var meter: JSONWorkMeter?
    var cursor: JSONWritingCursor?
    var finished = false
    init(value: JSON, writer: JSONAsyncWriter) { self.value = value; self.writer = writer }
    func next() throws -> [UInt8]? {
        guard !finished else { return nil }
        do {
            if cursor == nil {
                let options = writer.options
                var meter = try JSONWorkMeter(limits: options.limits, domain: .writing)
                guard writer.chunkSize > 0, UInt64(writer.chunkSize) <= options.limits[.chunkBytes],
                      options.indentation.map({ (0...8).contains($0) }) ?? true else {
                    throw JSONFailure(.configuration, code: .invalidLimits)
                }
                try JSONAdmission.value(value, meter: &meter)
                self.meter = consume meter
                cursor = JSONWritingCursor(value: value, options: options)
            }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(writer.chunkSize)
            while bytes.count < writer.chunkSize, let byte = try cursor!.next(meter: &meter!) {
                try meter!.charge(.outputBytes); try meter!.retain(1); bytes.append(byte)
            }
            try meter!.checkpoint()
            if bytes.isEmpty { finished = true; return nil }
            // The consumer owns the chunk from here, as a sink owns an accepted one.
            try meter!.release(UInt64(bytes.count))
            return bytes
        } catch { finished = true; throw error }
    }
}
