// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import JSON

// Regression candidates for PR #262. Tests intentionally retain the pre-PR
// semantics; do not make a new EncodingError expectation the oracle.
private enum Marker262: Error, Equatable { case caller, unexpectedSuccess }

private func tree262<T: Encodable>(_ value: T, options: JSONWritingOptions = .init(),
                                  coding: JSONCodingOptions = .init()) throws -> [UInt8] {
    let state = JSONCodingState(options: coding,
        meter: try JSONWorkMeter(limits: options.limits.intersection(coding.limits), domain: .coding))
    let box = try JSONValueEncoder.encodeBox(value, state: state)
    let bytes = try JSONWriter(options: options).write(encoded: box, meter: &state.meter)
    try state.meter.work(UInt64(bytes.count))
    try state.meter.retain(UInt64(bytes.count))
    return bytes
}

private func stream262<T: Encodable>(_ value: T, options: JSONWritingOptions = .init(),
                                    coding: JSONCodingOptions = .init()) throws -> [UInt8] {
    var bytes: [UInt8] = []
    try JSONWriter(options: options).encode(value, into: &bytes, coding: coding)
    return bytes
}

private func error262(_ body: () throws -> Void) -> any Error {
    do { try body(); Issue.record("Expected failure"); return Marker262.unexpectedSuccess }
    catch { return error }
}

private func requireSameResource262<T: Encodable>(_ value: T, _ metric: JSONResourceMetric,
                                                   _ limit: UInt64) throws {
    var limits = JSONLimits.balanced
    limits[metric] = limit
    let coding = JSONCodingOptions(limits: limits)
    let reference = try #require(error262 { _ = try tree262(value, coding: coding) } as? JSONFailure)
    let actual = try #require(error262 { _ = try stream262(value, coding: coding) } as? JSONFailure)
    #expect(reference.category == .resource)
    #expect(reference.code == .limitExceeded)
    #expect(reference.resource?.metric == metric)
    #expect(reference.resource?.domain == .coding)
    #expect(reference.resource?.limit == limit)
    #expect(actual == reference)
}

private final class Keeper262 {
    var encoder: (any Encoder)?
    var keyed: KeyedEncodingContainer<JSONCodingKey>?
}
private struct KeepWritten262: Encodable {
    let keeper: Keeper262
    func encode(to encoder: any Encoder) throws {
        keeper.encoder = encoder
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        try c.encode(1, forKey: JSONCodingKey("a"))
        keeper.keyed = c
    }
}
private struct LateWrite262: Encodable {
    func encode(to encoder: any Encoder) throws {
        let keeper = Keeper262()
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        try c.encode(KeepWritten262(keeper: keeper), forKey: JSONCodingKey("child"))
        try keeper.keyed?.encode(2, forKey: JSONCodingKey("late"))
        #expect(keeper.encoder?.codingPath.map(\.stringValue) == ["child"])
        try c.encode(3, forKey: JSONCodingKey("sibling"))
    }
}
private struct ParentWrite262: Encodable {
    let keeper: Keeper262
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        try c.encode(1, forKey: JSONCodingKey("v"))
        try keeper.keyed?.encode(3, forKey: JSONCodingKey("late"))
    }
}
private struct Reentry262: Encodable {
    func encode(to encoder: any Encoder) throws {
        let keeper = Keeper262()
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        keeper.keyed = c
        try c.encode(ParentWrite262(keeper: keeper), forKey: JSONCodingKey("child"))
    }
}
private struct Twice262: Encodable {
    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(1)
        try c.encode(2)
    }
}
private struct Leaf262: Encodable {
    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(1)
    }
}
private final class WeakState262 {
    weak var state: JSONCodingState?
}
private struct DetachedSpare262: Encodable {
    let probe: WeakState262
    let fails: Bool
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        let child = c.superEncoder(forKey: JSONCodingKey("child"))
        let native = try #require(child as? JSONNativeEncoder)
        probe.state = native.state
        var nested = child.container(keyedBy: JSONCodingKey.self)
        try nested.encode(Leaf262(), forKey: JSONCodingKey("x"))
        if fails { throw Marker262.caller }
    }
}
private struct Replace262: Encodable {
    let repeats: Int
    let suffix: String
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: JSONCodingKey.self)
        try c.encode(0, forKey: JSONCodingKey("first"))
        try c.encode(suffix, forKey: JSONCodingKey("suffix"))
        for i in 1...repeats { try c.encode(i, forKey: JSONCodingKey("first")) }
    }
}

@Suite struct CodableCompatibility262Tests {
    @Test func numericWorkCannotBeBypassed() throws {
        try requireSameResource262(123, .numericWorkUnits, 0)
        try requireSameResource262(1.25, .numericWorkUnits, 0)
        try requireSameResource262([123, 456], .numericWorkUnits, 3)
        try requireSameResource262([1.25, 2.5], .numericWorkUnits, 3)
    }
    @Test func emptyFastArraysNeedDepth() throws {
        try requireSameResource262([Int](), .maxDepth, 0)
        try requireSameResource262([String](), .maxDepth, 0)
        try requireSameResource262([Double](), .maxDepth, 0)
    }
    @Test func escapedWrittenContainerRemainsMutableWithinInvocation() throws {
        let expected = Array(#"{"child":{"a":1,"late":2},"sibling":3}"#.utf8)
        #expect(try tree262(LateWrite262()) == expected)
        #expect(try stream262(LateWrite262()) == expected)
    }
    @Test func parentContainerCanBeUsedFromChildCallback() throws {
        let expected = Array(#"{"child":{"v":1},"late":3}"#.utf8)
        #expect(try tree262(Reentry262()) == expected)
        #expect(try stream262(Reentry262()) == expected)
    }
    @Test func doubleSingleValuePreservesPayloadAndContext() throws {
        let reference = error262 { _ = try tree262(Twice262()) }
        let actual = error262 { _ = try stream262(Twice262()) }
        guard case EncodingError.invalidValue(let a, let ac) = reference,
              case EncodingError.invalidValue(let b, let bc) = actual else {
            Issue.record("Expected both invalidValue"); return
        }
        let expected = try #require(a as? JSON)
        #expect(b as? JSON == expected)
        #expect(ac.codingPath.map(\.stringValue) == bc.codingPath.map(\.stringValue))
        #expect(ac.codingPath.map(\.intValue) == bc.codingPath.map(\.intValue))
        #expect(ac.debugDescription == bc.debugDescription)
        #expect(ac.underlyingError == nil && bc.underlyingError == nil)
    }
    @Test(arguments: [false, true]) func detachedNativeSparesDoNotLeak(fails: Bool) throws {
        let weakState = WeakState262()
        if fails {
            let error = error262 { _ = try stream262(DetachedSpare262(probe: weakState, fails: true)) }
            #expect(error as? Marker262 == .caller)
        } else {
            #expect(try stream262(DetachedSpare262(probe: weakState, fails: false)) == Array(#"{"child":{"x":1}}"#.utf8))
        }
        #expect(weakState.state == nil)
    }
    @Test func repeatedKeyBudgetIsBoundedAndOutputIsFinalDocument() throws {
        let model = Replace262(repeats: 40, suffix: String(repeating: "x", count: 16_384))
        let expected = try tree262(model)
        var limits = JSONLimits.balanced
        limits[.outputBytes] = UInt64(expected.count)
        #expect(try stream262(model, options: .init(limits: limits)) == expected)
        limits[.outputBytes] -= 1
        let coding = JSONCodingOptions(limits: limits)
        try requireSameResource262(model, .outputBytes, limits[.outputBytes])
        var buffer: [UInt8] = [1, 2, 3]
        #expect(throws: JSONFailure.self) { try JSONWriter().encode(model, into: &buffer, coding: coding) }
        #expect(buffer == [1, 2, 3])
        // An intentionally tight work quota must fail, never silently undercharge.
        limits = .balanced
        limits[.workUnits] = 20_000
        let failure = error262 { _ = try stream262(model, coding: .init(limits: limits)) }
        let typed = try #require(failure as? JSONFailure)
        #expect(typed.resource?.metric == .workUnits)
    }
    @Test func repeatedKeyMeasuredWorkBoundary() throws {
        let model = Replace262(repeats: 16, suffix: String(repeating: "x", count: 4096))
        // Measure the streaming algorithm itself, even under a sub-profile
        // budget for which the public writer selects the compatibility tree.
        func measured(_ limits: JSONLimits) throws -> ([UInt8], UInt64) {
            let state = JSONCodingState(options: .init(limits: limits),
                meter: try JSONWorkMeter(limits: limits, domain: .coding))
            let bytes = try JSONStreamWriter.encode(model, options: .init(), state: state, seed: 262)
            try state.meter.work(UInt64(bytes.count))
            try state.meter.retain(UInt64(bytes.count))
            try state.check()
            return (bytes, state.meter.used(.workUnits))
        }
        let (bytes, total) = try measured(.balanced)
        #expect(bytes == (try tree262(model)))
        var limits = JSONLimits.balanced
        limits[.workUnits] = total
        #expect(try measured(limits).0 == bytes)
        limits[.workUnits] = total - 1
        let failure = try #require(error262 { _ = try measured(limits) } as? JSONFailure)
        #expect(failure.resource?.metric == .workUnits)
        #expect(failure.resource?.limit == total - 1)
        #expect(failure.resource?.attemptedUsage == total)
    }
    @Test func tightPublicWorkBudgetSelectsTreeWithoutReplayingCallbacks() throws {
        final class Counter { var calls = 0 }
        struct Counted: Encodable {
            let counter: Counter
            func encode(to encoder: any Encoder) throws {
                counter.calls += 1
                try Reentry262().encode(to: encoder)
            }
        }
        let expected = try tree262(Reentry262())
        var limits = JSONLimits.balanced
        limits[.workUnits] = 1000
        let counter = Counter()
        #expect(try stream262(Counted(counter: counter), coding: .init(limits: limits)) == expected)
        #expect(counter.calls == 1)
    }
    @Test func modelKeyCeilingCharacterizesExistingWriterPolicy() throws {
        struct Model: Encodable {
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: JSONCodingKey.self)
                try c.encode(1, forKey: JSONCodingKey("long"))
            }
        }
        var limits = JSONLimits.balanced
        limits[.keyBytes] = 0
        let coding = JSONCodingOptions(limits: limits)
        #expect(try tree262(Model(), coding: coding) == Array(#"{"long":1}"#.utf8))
        #expect(try stream262(Model(), coding: coding) == Array(#"{"long":1}"#.utf8))
        let typed = try #require(error262 { _ = try JSONValueEncoder(options: coding).encode(Model()) } as? JSONFailure)
        #expect(typed.resource?.metric == .keyBytes)
    }
    @Test func cancelledCallbackDoesNotPublishToCallerBuffer() async {
        struct Cancelling: Encodable {
            func encode(to encoder: any Encoder) throws {
                withUnsafeCurrentTask { $0?.cancel() }
                var c = encoder.singleValueContainer()
                try c.encode(1)
            }
        }
        let task = Task {
            var bytes: [UInt8] = [1, 2, 3]
            do {
                try JSONWriter().encode([Cancelling()], into: &bytes)
                Issue.record("Cancelled call succeeded")
            } catch {
                #expect(error as? JSONFailure == .cancelled)
            }
            return bytes
        }
        #expect(await task.value == [1, 2, 3])
    }
    @Test func cancellationInOwnedWorkIsTypedAndDoesNotSucceed() async throws {
        let task = Task {
            let meter = try JSONWorkMeter(limits: .balanced, domain: .coding)
            let state = JSONCodingState(options: .init(), meter: meter)
            state.meter.checkpointObserver = { work in
                if work >= 32 { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return try JSONStreamWriter.encode(Array(repeating: 123, count: 4096),
                                               options: .init(), state: state)
        }
        await #expect(throws: JSONFailure.cancelled) { try await task.value }
    }
}
