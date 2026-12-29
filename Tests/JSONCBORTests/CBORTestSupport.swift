// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONCBOR

func bytes(_ hex: String) -> [UInt8] {
    let digits = hex.utf8.filter { $0 != 32 }.map { UInt8($0 < 58 ? $0 - 48 : $0 - 87) }
    return stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] }
}
func hex(_ bytes: some Sequence<UInt8>) -> String {
    let digits = Array("0123456789abcdef")
    return String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] })
}
extension CBORWritingOptions { static let deterministic = Self(isDeterministic: true) }
extension CBORParsingOptions { static let deterministic = Self(requiresDeterministicEncoding: true) }

/// The failure of a CBOR read, or nil when it succeeds.
func readFailure(_ hex: String, _ options: CBORParsingOptions = .init()) -> JSONFailure? {
    do { _ = try CBOR.parse(bytes(hex), options: options); return nil } catch { return error }
}
func number(_ text: String) throws -> JSONNumber { try JSONNumber(parsing: text, limits: .offline) }
/// `JSON` has no literal for fractions, because a `Double` would not keep the written digits.
let jsonHalf = JSON.number(try! JSONNumber(parsing: "0.5", limits: .balanced)), jsonTenth = JSON.number(try! JSONNumber(parsing: "0.1", limits: .balanced))
