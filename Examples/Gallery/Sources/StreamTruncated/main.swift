import Foundation
import JSON
import JSONStreaming

/// Delivers a file in 16-byte chunks, as a socket or pipe might.
func chunks(of name: String) throws -> AsyncStream<[UInt8]> {
    let bytes = Array(try Data(contentsOf: URL(fileURLWithPath: name)))
    return AsyncStream { stream in
        for start in stride(from: 0, to: bytes.count, by: 16) {
            stream.yield(Array(bytes[start...].prefix(16)))
        }
        stream.finish()
    }
}

var records = 0
do {
    for try await order in NDJSONValueSequence(try chunks(of: "truncated.ndjson")) {
        records += 1
        print("record \(records): \(order["id"]!), \(order["amount"]!)")
    }
    print("complete: \(records) records")
} catch let failure as JSONFailure {
    print("incomplete after \(records) records: \(failure.code)")
    if let record = failure.location?.record {
        print("stopped in record \(record)")
    }
}
