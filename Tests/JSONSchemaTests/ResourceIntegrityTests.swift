// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
@testable import JSONSchema

// The embedded meta-schemas still pass through the caller's meter: quotas,
// document counts and cancellation apply as they did to the packaged files.
@Test func embeddedBuiltinsAreChargedToTheCallersMeter() async throws {
    var meter = try JSONWorkMeter(limits: .balanced, domain: .schemaCompilation)
    let documents = try JSONSchemaRegistry.loadBuiltins(meter: &meter)
    #expect(documents.count == 9)
    let bytes = JSONSchemaRegistry.builtinMetaSchemas.reduce(UInt64(0)) { $0 + $1.bytes }
    #expect(meter.used(.schemaBytes) == bytes && meter.used(.workUnits) >= bytes)
    var limits = JSONLimits.balanced; limits[.compileWorkUnits] = 100
    var exhausted = try JSONWorkMeter(limits: limits, domain: .schemaCompilation)
    #expect(throws: JSONFailure.self) { _ = try JSONSchemaRegistry.loadBuiltins(meter: &exhausted) }
    var small = JSONLimits.balanced; small[.inputBytes] = 1_000
    var bounded = try JSONWorkMeter(limits: small, domain: .schemaCompilation)
    #expect(throws: JSONFailure.self) { _ = try JSONSchemaRegistry.loadBuiltins(meter: &bounded) }
    let task = Task {
        var limits = JSONLimits.balanced; limits[.cancellationQuantum] = 1
        var meter = try JSONWorkMeter(limits: limits, domain: .schemaCompilation)
        meter.checkpointObserver = { work in if work > 0 { withUnsafeCurrentTask { $0?.cancel() } } }
        #expect(throws: JSONFailure.cancelled) { _ = try JSONSchemaRegistry.loadBuiltins(meter: &meter) }
    }
    try await task.value
}
