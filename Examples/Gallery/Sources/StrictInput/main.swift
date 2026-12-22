import Foundation
import JSON

let input = try Data(contentsOf: URL(fileURLWithPath: "duplicate-key.json"))
do {
    let order = try JSON.parse(input)
    print("accepted: \(order)")
} catch let failure as JSONFailure {
    let offset = Int(failure.location!.byteOffset)
    print("rejected: \(failure.code) at byte \(offset)")
    let found = input[offset...].prefix(8)
    print("found: \(String(decoding: found, as: UTF8.self))")
}
