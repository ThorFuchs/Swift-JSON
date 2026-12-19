// SPDX-License-Identifier: Apache-2.0
import Foundation
/// An owned byte chunk delivered by a caller source or accepted by a sink.
///
/// Construction does not enforce limits. Readers check chunk capacity after the
/// source delivers it; the source's prior allocation remains caller-owned.
public struct JSONByteChunk: Sendable, Equatable {
    /// The owned chunk bytes; construction itself does not enforce source admission limits.
    public let bytes: [UInt8]
    /// Owns the delivered bytes; source/sink admission checks occur in the consuming operation.
    ///
    /// - Parameters:
    ///   - bytes: The UTF-8 bytes supplied by the caller.
    public init(_ bytes: [UInt8]) { self.bytes = bytes }
    /// Owns the delivered bytes; source/sink admission checks occur in the consuming operation.
    ///
    /// - Parameters:
    ///   - data: The owned input bytes supplied by the caller.
    public init(_ data: Data) { bytes = Array(data) }
    /// The number of owned bytes in this chunk.
    public var count: Int { bytes.count }
}
/// A block of UTF-8 bytes that a streaming source may yield.
///
/// Streaming sequences accept any `AsyncSequence` whose elements conform:
/// single bytes (`URLSession.AsyncBytes`, `FileHandle.AsyncBytes`), `[UInt8]`,
/// `ArraySlice<UInt8>`, `Data` and ``JSONByteChunk``. A source of single bytes
/// is pulled once per byte, so chunked sources are faster.
public protocol JSONByteBlock {
    /// The collection the block's bytes are read through.
    associatedtype JSONBytes: Collection where JSONBytes.Element == UInt8
    /// The block's bytes, in order.
    var jsonBytes: JSONBytes { get }
}
extension JSONByteChunk: JSONByteBlock {
    /// The chunk's owned bytes.
    public var jsonBytes: [UInt8] { bytes }
}
extension UInt8: JSONByteBlock {
    /// The byte itself.
    public var jsonBytes: CollectionOfOne<UInt8> { CollectionOfOne(self) }
}
extension Array: JSONByteBlock where Element == UInt8 {
    /// The array itself.
    public var jsonBytes: [UInt8] { self }
}
extension ArraySlice: JSONByteBlock where Element == UInt8 {
    /// The slice itself.
    public var jsonBytes: ArraySlice<UInt8> { self }
}
extension Data: JSONByteBlock {
    /// The data itself.
    public var jsonBytes: Data { self }
}
