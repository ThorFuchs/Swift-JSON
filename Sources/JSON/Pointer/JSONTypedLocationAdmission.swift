// SPDX-License-Identifier: Apache-2.0

// One invocation owns this helper's path storage. The existing pointer and
// diagnostic byte capacities apply to the RFC 6901 spelling, including escapes.
// A diagnostic may describe a refused negative index; a resolved location may not.
internal struct JSONTypedLocationAdmission {
    private var encodedBytes: UInt64 = 0
    private let diagnosticPrefixBytes: UInt64
    private var count: UInt64 = 0

    init(diagnosticPrefixBytes: UInt64 = 0) { self.diagnosticPrefixBytes = diagnosticPrefixBytes }
    var byteCount: UInt64 { encodedBytes }

    mutating func admit(_ part: JSONLocationComponent, diagnostic: Bool,
                        meter: inout JSONWorkMeter) throws -> JSONKey {
        count = try meter.adding(.pointerTokens, count, 1)
        try meter.work()
        let token: JSONKey
        switch part {
        case .key(let key):
            token = key
        case .index(let index):
            guard diagnostic || index >= 0 else { throw JSONFailure(.pointer, code: .invalidIndex) }
            // Fixed maximum signed Int decimal spelling, on all supported hosts.
            try meter.retain(21)
            let text = String(index)
            token = try JSONKey(text, meter: &meter)
            // Retain the decimal spelling before releasing its bounded scratch.
            try admitTokenBytes(token, diagnostic: diagnostic, meter: &meter)
            try meter.release(21)
            return token
        }
        try admitTokenBytes(token, diagnostic: diagnostic, meter: &meter)
        return token
    }

    private mutating func admitTokenBytes(_ token: JSONKey, diagnostic: Bool,
                                          meter: inout JSONWorkMeter) throws {
        encodedBytes = try meter.adding(.pointerBytes, encodedBytes, 1)
        if diagnostic { _ = try meter.adding(.diagnosticBytes, diagnosticPrefixBytes, encodedBytes) }
        var keyBytes: UInt64 = 0
        for byte in token.string.utf8 {
            try meter.work()
            keyBytes = try meter.adding(.keyBytes, keyBytes, 1)
            encodedBytes = try meter.adding(.pointerBytes, encodedBytes, byte == 47 || byte == 126 ? 2 : 1)
            if diagnostic { _ = try meter.adding(.diagnosticBytes, diagnosticPrefixBytes, encodedBytes) }
            try meter.charge(.aggregateTextBytes)
            try meter.retain(1)
        }
        try meter.retain(JSONLogicalWeights.indexSlot)
    }
}
