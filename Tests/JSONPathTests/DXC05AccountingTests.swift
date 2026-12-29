// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONPath

@Test func dxWaveJSONPathAccountedRootAndMeter() throws {
    var meter = try JSONWorkMeter(limits: .balanced, domain: .core)
    let authority = meter.continuation
    let plan = try JSONPathCompiler.compileAccounted("$[1,0,1]", meter: &meter)
    let root = try JSONParser().parse(Array("[null,1]".utf8), meter: &meter)
    let nodes = meter.used(.nodes), work = meter.used(.workUnits)
    let matches = try JSONPathEvaluator.evaluateAccounted(root, using: plan, meter: &meter)
    try authority.check(&meter)
    #expect(meter.used(.nodes) == nodes)
    #expect(meter.used(.workUnits) > work)
    let expected = try JSONPathCompiler().compile("$[1,0,1]").evaluate(root)
    #expect(matches.map(\.value) == expected.map(\.value))
    #expect(matches.map(\.location) == expected.map(\.location))
    #expect(matches.map(\.normalizedPath) == expected.map(\.normalizedPath))
}

@Test func dxWaveJSONPathAccountedFailureRestoresTerminalMeter() throws {
    var bad = try JSONWorkMeter(limits: .balanced, domain: .core)
    do { _ = try JSONPathCompiler.compileAccounted("$[", meter: &bad); Issue.record("Expected syntax error") }
    catch is JSONPathCompilationFailure {}
    #expect(throws: JSONPathCompilationFailure.self) { try bad.checkpoint() }
    var limits = JSONLimits.balanced; limits[.outputBytes] = 1
    var meter = try JSONWorkMeter(limits: limits, domain: .core)
    let plan = try JSONPathCompiler.compileAccounted("$[*]", meter: &meter)
    let root = try JSONParser().parse(Array("[1]".utf8), meter: &meter)
    do { _ = try JSONPathEvaluator.evaluateAccounted(root, using: plan, meter: &meter); Issue.record("Expected output limit") }
    catch let failure as JSONFailure { #expect(failure.resource?.metric == .outputBytes) }
    #expect(throws: JSONFailure.self) { try meter.checkpoint() }
}
