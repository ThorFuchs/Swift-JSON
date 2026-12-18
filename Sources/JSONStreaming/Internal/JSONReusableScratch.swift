// SPDX-License-Identifier: Apache-2.0
import JSON
/// Exclusive iterator state; no global buffers or detached producer.
final class JSONStreamInput<Upstream: AsyncIteratorProtocol> where Upstream.Element: JSONByteBlock {
    var upstream: Upstream
    var meter: JSONWorkMeter
    var bytes: [UInt8] = []
    var index = 0
    var eof = false
    var failed = false
    // Nonzero only for the fresh, private complete-collection operation.
    private var collectedBytes: UInt64 = 0
    init(upstream: Upstream, limits: JSONLimits) throws {
        self.upstream = upstream; meter = try JSONWorkMeter(limits: limits, domain: .streaming)
    }
    var liveChunkBytes: UInt64 { UInt64(bytes.count) }
    func ensureBytes(isolation: isolated (any Actor)? = #isolation) async throws -> Bool {
        if index < bytes.count { return true }
        try meter.release(UInt64(bytes.count)); bytes = []; index = 0
        while !eof {
            try meter.checkpoint(); try meter.work()
            guard let block = try await upstream.next(isolation: isolation) else { try meter.checkpoint(); eof = true; return false }
            let chunk = block.jsonBytes
            try meter.checkpoint(); try meter.require(.chunkBytes, UInt64(chunk.count))
            try meter.charge(.totalInputBytes, UInt64(chunk.count))
            for byte in chunk { try meter.work(); try meter.retain(1); bytes.append(byte) }
            if !bytes.isEmpty { return true }
        }
        return false
    }
    // Transfer the entire conservative record reservation (including charged
    // parser residue), plus one new logical array slot, into lifetime ownership.
    // Never re-admit the value or refund its storage at the next record boundary.
    func stageCollectedValue(count: Int, maximumCount: UInt64, outerFrames: UInt64 = 0) throws {
        try meter.checkpoint()
        let next = UInt64(count) + 1
        let maximum = min(maximumCount, meter.limits[.arrayItems])
        guard next <= maximum else {
            let failure = JSONFailure(.resource, code: .limitExceeded,
                resource: .init(domain: .streaming, metric: .arrayItems, limit: maximum, attemptedUsage: next))
            meter.recordFailure(failure)
            throw failure
        }
        try meter.require(.arrayItems, next)
        try meter.work()
        try meter.retain(JSONLogicalWeights.arraySlot)
        let ordinary = liveChunkBytes + outerFrames * JSONLogicalWeights.frame
        let retained = meter.used(.retainedBytes)
        guard retained >= ordinary, retained - ordinary >= collectedBytes else {
            throw JSONFailure(.configuration, code: .invalidOperation)
        }
        collectedBytes = retained - ordinary
    }

    func resetRecord(outerFrames: UInt64 = 0) throws {
        let ordinary = liveChunkBytes + outerFrames * JSONLogicalWeights.frame
        if collectedBytes == 0 { try meter.resetRecord(liveBytes: ordinary); return }
        let live = try meter.adding(.retainedBytes, ordinary, collectedBytes)
        try meter.resetRecord(liveBytes: live)
    }
}
