// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONTransform

@Test func dxWaveTransformOrderAndEmpty() throws {
    let root = try JSON.parse(#"[null,9007199254740993]"#)
    let plan = try JSONTransformProgram.compile(".[], .[0]")
    let report = try plan.collectComplete(input: root)
    #expect(report.result.map(\.value) == [.null, try JSON.parse("9007199254740993"), .null])
    #expect(try JSONTransformProgram.compile("empty").collectComplete(input: root).result.isEmpty)
    #expect(report.statistics[.workUnits] > 0)
}

@Test func dxWaveTransformCountAndRetention() throws {
    let plan = try JSONTransformProgram.compile("1,2,3")
    var limits = JSONTransformLimits(); limits[.results] = 3
    let report = try plan.collectComplete(input: .null, limits: limits)
    #expect(report.result.map(\.value) == [1,2,3])
    limits[.results] = 2
    do { _ = try plan.collectComplete(input: .null, limits: limits); Issue.record("Expected result cap") }
    catch let failure as JSONTransformFailure { #expect(failure.category == .resource && failure.metric == "results") }
    limits[.results] = 3
    let peak = report.statistics.peakLogicalRetainedBytes
    limits.json[.retainedBytes] = peak
    #expect(try plan.collectComplete(input: .null, limits: limits).result.count == 3)
    limits.json[.retainedBytes] = peak - 1
    do { _ = try plan.collectComplete(input: .null, limits: limits); Issue.record("Expected retained cap") }
    catch let failure as JSONTransformFailure { #expect(failure.category == .resource && failure.metric == "retainedBytes") }
}

@Test func dxWaveTransformProviderAndLateFailure() throws {
    struct Refused: Error {}
    var pulls = 0
    let plan = try JSONTransformProgram.compile("1, inputs")
    do {
        _ = try plan.collectComplete(input: .null, source: { pulls += 1; if pulls == 1 { return .null }; throw Refused() })
        Issue.record("Late provider failure must not return a collection")
    } catch let failure as JSONTransformFailure { #expect(failure.category == .provider) }
    #expect(pulls == 2)
    let good = try plan.collectComplete(input: .null, source: { nil })
    #expect(good.result.map(\.value) == [1])
}

@Test func dxWaveTransformCollectionSlots() throws {
    let plan = try JSONTransformProgram.compile("1,2,3")
    var limits = JSONTransformLimits(); limits[.collectionValues] = 0
    do { _ = try plan.collectComplete(input: .null, limits: limits); Issue.record("Expected live slot cap") }
    catch let failure as JSONTransformFailure { #expect(failure.category == .resource && failure.metric == "collectionValues") }
}

@Test func dxWaveSharedTransformCollectors() async throws {
    let plan = try JSONTransformProgram.compile(".[], .[0]")
    let results = try await withThrowingTaskGroup(of: [JSON].self) { group in
        for i in 1...4 {
            group.addTask { try plan.collectComplete(input: .array([.number(JSONNumber(integer: i)), .null])).result.map(\.value) }
        }
        var result: [[JSON]] = []
        for try await value in group { result.append(value) }
        return result
    }
    #expect(results.count == 4)
    for i in 1...4 { let n = JSON.number(JSONNumber(integer: i)); #expect(results.contains([n, .null, n])) }
}
