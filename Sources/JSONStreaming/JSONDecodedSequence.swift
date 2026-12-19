// SPDX-License-Identifier: Apache-2.0
import JSON
/// Models decoded one by one from a sequence of JSON values, such as NDJSON
/// records, JSON text sequence entries or the elements of a top-level array.
///
/// Each value is decoded with the Codable path and `coding` as it arrives; a
/// decoding error ends the iteration like any other error.
public struct JSONDecodedSequence<Base: AsyncSequence, Model: Decodable>: AsyncSequence where Base.Element == JSON {
    /// Each decoded model.
    public typealias Element = Model
    let base: Base
    let coding: JSONCodingOptions
    /// Creates an iterator over the base sequence's values.
    public func makeAsyncIterator() -> Iterator { .init(base: base.makeAsyncIterator(), coding: coding) }
    /// Exclusive pull iterator; never call next concurrently.
    public struct Iterator: AsyncIteratorProtocol {
        private var base: Base.AsyncIterator
        private let coding: JSONCodingOptions
        fileprivate init(base: Base.AsyncIterator, coding: JSONCodingOptions) { self.base = base; self.coding = coding }
        /// Pulls and decodes the next value.
        ///
        /// - Returns: The next model, or nil at the end.
        /// - Throws: Errors of the base sequence, or `DecodingError` and `JSONFailure` from decoding.
        public mutating func next() async throws -> Model? { try await next(isolation: nil) }
        /// Pulls and decodes the next value on the caller's actor.
        ///
        /// - Parameter actor: The caller's isolation, passed on to the base sequence.
        /// - Returns: The next model, or nil at the end.
        /// - Throws: Errors of the base sequence, or `DecodingError` and `JSONFailure` from decoding.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws -> Model? {
            guard let value = try await base.next(isolation: actor) else { return nil }
            return try value.decode(Model.self, coding: coding)
        }
    }
}
extension JSONDecodedSequence: Sendable where Base: Sendable {}
extension AsyncSequence where Element == JSON {
    /// Decodes each JSON value of this sequence as a model.
    ///
    /// ```swift
    /// for try await event in NDJSONValueSequence(request.body).decoded(as: Event.self) { ... }
    /// ```
    ///
    /// - Parameters:
    ///   - type: The model type.
    ///   - coding: The coding strategies and limits for each value.
    /// - Returns: A sequence of decoded models.
    public func decoded<Model: Decodable>(as type: Model.Type, coding: JSONCodingOptions = .init()) -> JSONDecodedSequence<Self, Model> {
        .init(base: self, coding: coding)
    }
}
extension JSONTopLevelArraySequence {
    /// The array's elements as plain values, without indexes or the completion event.
    ///
    /// The sequence ends after the last element once the array, trailing whitespace
    /// and EOF are certified; use `decoded(as:)` on it for models.
    public var elements: some AsyncSequence<JSON, any Error> {
        compactMap { event -> JSON? in
            if case .element(_, let value) = event { return value }
            return nil
        }
    }
}
