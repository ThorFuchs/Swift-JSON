// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONSchema
import Testing

private func resourcePlan(_ text: String) throws -> CompiledJSONSchema {
    try JSONSchemaCompiler().compileReport(JSONParser().parse(text)).result
}
private func resourceRefuses(_ metric: JSONResourceMetric,_ body: () throws -> Void) throws {
    do { try body(); Issue.record("Expected resource refusal: \(metric)") }
    catch let failure as JSONFailure {
        #expect(failure.category == .resource && failure.resource?.metric == metric)
    }
}
private struct D02QualificationFailure: Error {
    let reason: String
}

@Test func d02DetailedCaptureExactBoundariesAndSpeculativeCharges() throws {
    let plan = try resourcePlan(#"{"anyOf":[{"allOf":[false,false]},true]}"#)
    let instance = JSON.null
    let report = try JSONSchemaValidator().validateDetailedReport(instance,against: plan)
    #expect(report.result.isValid && report.result.diagnosticsComplete)
    #expect(report.statistics[.issues] == 2 && report.statistics[.diagnosticBytes] > 0)
    let output = try report.result.output()
    #expect(output.objectValue?["annotations"] == .array([]))
    let boundaries: [(JSONResourceMetric,UInt64)] = [
        (.issues,report.statistics[.issues]),
        (.diagnosticBytes,report.statistics[.diagnosticBytes]),
        (.workUnits,report.statistics[.workUnits]),
        (.evaluationWorkUnits,report.statistics[.evaluationWorkUnits]),
        (.retainedBytes,report.statistics.peakLogicalRetainedBytes)
    ]
    for (metric,amount) in boundaries {
        #expect(amount > 0)
        var limits = JSONLimits.balanced
        limits[metric] = amount
        let exact = try JSONSchemaValidator(options: .init(limits: limits)).validateDetailedReport(instance,against: plan)
        #expect(exact.result.isValid && exact.result.diagnosticsComplete)
        #expect(exact.statistics == report.statistics)
        limits[metric] -= 1
        try resourceRefuses(metric) {
            _ = try JSONSchemaValidator(options: .init(limits: limits)).validateDetailed(instance,against: plan)
        }
    }
    var zero = JSONLimits.balanced
    zero[.issues] = 0
    zero[.diagnosticBytes] = 0
    let best = try JSONSchemaValidator(options: .init(limits: zero,diagnosticPolicy: .bestEffort))
        .validateDetailed(instance,against: plan)
    #expect(best.isValid && best.diagnosticsComplete)
    #expect(try best.output() == output)

    let annotationPlan = try resourcePlan(#"{"title":"retained annotation"}"#)
    let annotation = try JSONSchemaValidator(options: .init(collectAnnotations: true))
        .validateDetailedReport(instance,against: annotationPlan)
    for metric in [JSONResourceMetric.annotationEntries,.annotationBytes] {
        let amount = annotation.statistics[metric]
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        let exact = try JSONSchemaValidator(options: .init(limits: limits,collectAnnotations: true))
            .validateDetailedReport(instance,against: annotationPlan)
        #expect(exact.statistics == annotation.statistics)
        limits[metric] -= 1
        try resourceRefuses(metric) {
            _ = try JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort,collectAnnotations: true))
                .validateDetailed(instance,against: annotationPlan)
        }
    }
}

@Test func d02DetailedArenaRetirementAndActualCaptureOwnership() throws {
    // Synthetic arena ownership test: immutable coordinates are caller-owned.
    // Reserve deliberately distinct payload sizes so every transfer is visible.
    let pointer = try JSONPointer(parsing: "")
    let uri = try JSONSchemaURI("urn:d02:arena#")
    let location = (pointer,pointer,uri)
    var meter = try JSONWorkMeter(limits: .balanced,domain: .schemaEvaluation)
    let arena = try JSONDetailedArena(root: location,owned: 0,meter: &meter)
    let slot = JSONDetailedFragment.unitBytes, edge = JSONDetailedFragment.edgeBytes
    #expect(meter.used(.retainedBytes) == slot)
    try meter.retain(41)
    let group = try arena.makeGroup(.anyOf,in: 0,location: location,owned: 41,meter: &meter)
    try meter.retain(73)
    let child = try arena.occurrence(at: location,owned: 73,meter: &meter)
    try meter.retain(11)
    try arena.recordError(JSONKey("false"),at: child,owned: 11,meter: &meter)
    try meter.charge(.issues)
    try meter.charge(.diagnosticBytes,125)
    try arena.close(child,valid: false,meter: &meter)
    try arena.attach(child,to: group,meter: &meter)
    #expect(meter.used(.retainedBytes) == 3*slot+2*edge+125)
    let work = meter.used(.workUnits)
    try arena.discardGroup(.anyOf,in: 0,meter: &meter)
    try arena.close(0,valid: true,meter: &meter)
    let retired = arena.result()
    // Slot reservations and the root's retained array capacity survive.
    // The retired child's/group's payload and edge storage do not.
    #expect(meter.used(.retainedBytes) == 3*slot+edge)
    #expect(meter.used(.issues) == 1 && meter.used(.diagnosticBytes) == 125)
    #expect(meter.used(.workUnits) > work)
    #expect(retired.isValid && retired.diagnosticsComplete && retired.units.count == 3)
    #expect(retired.units[0].children.isEmpty && retired.units[0].edgeReservation == edge)
    for unit in retired.units.dropFirst() {
        #expect(unit.retired && unit.payloadBytes == 0 && unit.edgeReservation == 0)
        #expect(unit.errorKeyword == nil && unit.annotation == nil && unit.children.isEmpty)
    }

    // Real evaluator: every nonretired unit must be reachable exactly once,
    // with retained output polarity. No orphaned live fragment is permitted.
    let plan = try resourcePlan(#"{"anyOf":[{"allOf":[false,false]},{"title":"winner"}],"not":false,"properties":{"x":{"title":"child"}}}"#)
    let input = try JSONParser().parse(#"{"x":1}"#)
    let report = try JSONSchemaValidator(options: .init(collectAnnotations: true))
        .validateDetailedCaptureWithReport(input,against: plan)
    let fragment = report.result
    #expect(fragment.isValid && fragment.diagnosticsComplete && report.statistics[.issues] >= 3)
    var pending = [0], reachable: Set<Int> = []
    while let index = pending.popLast() {
        guard fragment.units.indices.contains(index), reachable.insert(index).inserted else {
            Issue.record("Invalid edge, cycle or multiple ownership"); continue
        }
        let unit = fragment.units[index]
        #expect(!unit.retired && !unit.omitted && unit.valid)
        #expect(unit.errorKeyword == nil)
        #expect(unit.edgeReservation >= UInt64(unit.children.count)*edge)
        pending.append(contentsOf: unit.children)
    }
    var live = UInt64(fragment.units.count)*slot, tombstones = 0
    for (index,unit) in fragment.units.enumerated() {
        #expect(reachable.contains(index) == !unit.retired)
        if unit.retired {
            tombstones += 1
            #expect(unit.payloadBytes == 0 && unit.edgeReservation == 0 && unit.children.isEmpty)
            #expect(unit.errorKeyword == nil && unit.annotation == nil)
        }
        live += unit.payloadBytes + unit.edgeReservation
    }
    #expect(tombstones > 0 && reachable.count > 1)
    #expect(report.statistics[.retainedBytes] >= live)
    #expect(report.statistics.peakLogicalRetainedBytes >= live)
    let materialized = try JSONDetailedValidationResult(fragment: fragment).output()
    #expect(materialized.objectValue?["valid"] == .boolean(true))
}

@Test func d02DetailedActiveCaptureCancellationIsTerminalAndPlanReusable() async throws {
    let branches = Array(repeating: "false",count: 32).joined(separator: ",")
    let plan = try resourcePlan("{\"allOf\":[" + branches + "]}")
    let instance = JSON.null
    let options = JSONSchemaOptions()
    let validator = JSONSchemaValidator(options: options)
    let complete = try validator.validateDetailedReport(instance,against: plan)
    #expect(!complete.result.isValid && complete.result.diagnosticsComplete)
    let threshold = complete.statistics[.workUnits]*3/4
    let task = Task.detached { () throws -> UInt64 in
        var meter = try JSONWorkMeter(limits: options.limits,domain: .schemaEvaluation)
        try JSONAdmission.value(instance,meter: &meter)
        guard meter.used(.workUnits) < threshold else {
            throw D02QualificationFailure(reason: "Cancellation threshold precedes actual capture")
        }
        // Existing invocation-local observer; no wall-clock race, semaphore,
        // new public hook or second evaluator. Only cancel after actual work.
        meter.checkpointObserver = { progress in
            if progress >= threshold { withUnsafeCurrentTask { $0?.cancel() } }
        }
        var evaluator = JSONSchemaEvaluation(plan: plan.plan,options: options)
        do {
            _ = try evaluator.evaluateDetailedCapture(instance,at: plan.plan.root,meter: &meter)
            throw D02QualificationFailure(reason: "Cancelled invocation published a fragment")
        } catch let cancellation as JSONFailure where cancellation.isCancellation {
            let issues = meter.used(.issues)
            guard meter.used(.workUnits) >= threshold, issues > 0 else {
                throw D02QualificationFailure(reason: "No evidence of active diagnostic capture")
            }
            do {
                try meter.checkpoint()
                throw D02QualificationFailure(reason: "Cancellation did not remain terminal")
            } catch let cancellation as JSONFailure where cancellation.isCancellation { return issues }
        }
    }
    let admittedBeforeCancellation = try await task.value
    #expect(admittedBeforeCancellation > 0)
    let replay = try validator.validateDetailedReport(instance,against: plan)
    #expect(replay.statistics == complete.statistics)
    #expect(try replay.result.output() == complete.result.output())
    let cancelledOutput = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        return try complete.result.output()
    }
    await #expect(throws: JSONFailure.cancelled) { _ = try await cancelledOutput.value }
    #expect(try complete.result.output() == replay.result.output())
}

@Test func d02DetailedOperationalRefusalsCannotBecomeBranchVerdicts() throws {
    let text = String(repeating: "a",count: 100)+"!"
    for keyword in ["allOf","anyOf","oneOf"] {
        let plan = try resourcePlan("{\"\(keyword)\":[true,{\"pattern\":\"^(a+)+$\"}]}")
        var limits = JSONLimits.balanced; limits[.regexSearchWorkUnits] = 2000
        try resourceRefuses(.regexSearchWorkUnits) {
            _ = try JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort))
                .validateDetailed(.string(text),against: plan)
        }
    }
    let number = JSON.number(try JSONNumber(parsing: "1e1000"))
    for schema in [#"{"not":{"multipleOf":3}}"#,#"{"if":{"multipleOf":3},"then":true,"else":true}"#,#"{"anyOf":[true,{"multipleOf":3}]}"#] {
        let plan = try resourcePlan(schema)
        var limits = JSONLimits.balanced; limits[.numericWorkUnits] = 40
        try resourceRefuses(.numericWorkUnits) {
            _ = try JSONSchemaValidator(options: .init(limits: limits,diagnosticPolicy: .bestEffort))
                .validateDetailed(number,against: plan)
        }
    }
    let cyclic = try resourcePlan(##"{"anyOf":[true,{"$ref":"#"}]}"##)
    do {
        _ = try JSONSchemaValidator(options: .init(diagnosticPolicy: .bestEffort)).validateDetailed(.null,against: cyclic)
        Issue.record("Nonproductive reference became a verdict")
    } catch let failure as JSONSchemaEvaluationFailure {
        #expect(failure.category == .nonproductiveReference)
    }
    let ordinary = try resourcePlan(#"{"anyOf":[true,false]}"#)
    let recovered = try JSONSchemaValidator().validateDetailed(.null,against: ordinary)
    #expect(recovered.isValid && recovered.diagnosticsComplete)
}

@Test func d02DetailedSharedPlanAndResultHaveIndependentInvocations() async throws {
    let plan = try resourcePlan(##"{"$id":"https://e.test/shared","$dynamicAnchor":"node","anyOf":[{"type":"null"},{"type":"object","properties":{"next":{"$dynamicRef":"#node"},"label":{"type":"string","pattern":"^(a|b)+$","title":"label"}},"required":["next","label"],"unevaluatedProperties":false}]}"##)
    let valid = try JSONParser().parse(#"{"next":{"next":null,"label":"aba"},"label":"bbb"}"#)
    let invalid = try JSONParser().parse(#"{"next":null,"label":"ab!"}"#)
    let validator = JSONSchemaValidator(options: .init(collectAnnotations: true))
    let positive = try validator.validateDetailedReport(valid,against: plan)
    let negative = try validator.validateDetailedReport(invalid,against: plan)
    #expect(positive.result.isValid && !negative.result.isValid)
    #expect(positive.result.diagnosticsComplete && negative.result.diagnosticsComplete)
    let positiveOutput = try positive.result.outputReport()
    let negativeOutput = try negative.result.outputReport()
    let count = try await withThrowingTaskGroup(of: Bool.self) { group in
        for index in 0..<32 {
            group.addTask {
                let isValid = index%2 == 0
                let expected = isValid ? positive : negative
                let expectedOutput = isValid ? positiveOutput : negativeOutput
                // Repeatedly materialize the SAME immutable captured value
                // across tasks, as well as running a fresh shared-plan capture.
                let replay = try expected.result.outputReport()
                let actual = try validator.validateDetailedReport(isValid ? valid : invalid,against: plan)
                let output = try actual.result.outputReport()
                var tight = JSONLimits.balanced
                tight[.outputBytes] = expectedOutput.statistics[.outputBytes]-1
                do { _ = try expected.result.output(limits: tight); return false }
                catch let failure as JSONFailure {
                    guard failure.resource?.metric == .outputBytes else { return false }
                }
                let afterRefusal = try expected.result.outputReport()
                return actual.result.isValid == isValid && actual.result.diagnosticsComplete
                    && actual.statistics == expected.statistics
                    && replay.result == expectedOutput.result && replay.statistics == expectedOutput.statistics
                    && output.result == expectedOutput.result && output.statistics == expectedOutput.statistics
                    && afterRefusal.result == expectedOutput.result && afterRefusal.statistics == expectedOutput.statistics
            }
        }
        var successful = 0
        for try await passed in group { if passed { successful += 1 } }
        return successful
    }
    #expect(count == 32)
}


@Test func d02DetailedActiveMaterializationCancellationIsTerminalAndResultReusable() async throws {
    // A wide, non-condensable group gives observable progress in both
    // construction and subsequent exact default-writer byte measurement.
    let branches = Array(repeating: "false",count: 32).joined(separator: ",")
    let plan = try resourcePlan("{\"allOf\":[" + branches + "]}")
    let result = try JSONSchemaValidator().validateDetailed(.null,against: plan)
    #expect(!result.isValid && result.diagnosticsComplete)

    let limits: JSONLimits = {
        var settings = JSONLimits.balanced
        settings[.cancellationQuantum] = 1
        return settings
    }()
    let baseline = try result.outputReport(limits: limits)
    let totalWork = baseline.statistics[.workUnits]
    let totalBytes = baseline.statistics[.outputBytes]
    let totalNodes = baseline.statistics[.nodes]
    guard totalBytes > 512, totalWork > totalBytes + 256, totalNodes > 1 else {
        throw D02QualificationFailure(reason: "Insufficient phase-separation witness")
    }
    // Prove the borrowed-meter route is exactly the public production route.
    // The test does not have a second renderer or a synthetic progress hook.
    var directMeter = try JSONWorkMeter(limits: limits,domain: .core)
    let direct = try result.materializeDetailed(meter: &directMeter)
    #expect(direct == baseline.result && directMeter.statistics() == baseline.statistics)
    #expect(UInt64(try JSONWriter().write(baseline.result).count) == totalBytes)

    // Each measured output byte requires at least one work unit. Therefore
    // a threshold within the final half-byte-count of work is necessarily
    // inside byte measurement (or fails the explicit progress assertion).
    // The early threshold must witness admitted nodes and no output bytes.
    // Quantum one makes the thresholds deterministic, not wall-clock races.
    let phases: [(String,UInt64,Bool)] = [
        ("construction",256,false),
        ("byte-measurement",totalWork-totalBytes/2,true)
    ]
    for (phase,threshold,measuring) in phases {
        let task = Task.detached { () throws -> UInt64 in
            var meter = try JSONWorkMeter(limits: limits,domain: .core)
            meter.checkpointObserver = { progress in
                if progress >= threshold { withUnsafeCurrentTask { $0?.cancel() } }
            }
            do {
                _ = try result.materializeDetailed(meter: &meter)
                throw D02QualificationFailure(reason: "Cancelled \(phase) published JSON")
            } catch let cancellation as JSONFailure where cancellation.isCancellation {
                let progress = meter.used(.workUnits)
                let nodes = meter.used(.nodes)
                let bytes = meter.used(.outputBytes)
                guard progress >= threshold, progress < totalWork, nodes > 0 else {
                    throw D02QualificationFailure(reason: "No active \(phase) witness")
                }
                if measuring {
                    guard nodes == totalNodes, bytes > 0, bytes < totalBytes else {
                        throw D02QualificationFailure(reason: "Cancellation not inside byte measurement")
                    }
                } else {
                    guard nodes < totalNodes, bytes == 0 else {
                        throw D02QualificationFailure(reason: "Cancellation not inside construction")
                    }
                }
                // A failed operation cannot be resumed or charged further.
                // Its terminal meter must keep returning cancellation.
                do {
                    try meter.work()
                    throw D02QualificationFailure(reason: "Cancelled meter accepted further work")
                } catch let cancellation as JSONFailure where cancellation.isCancellation {}
                do {
                    try meter.checkpoint()
                    throw D02QualificationFailure(reason: "Cancellation did not remain terminal")
                } catch let cancellation as JSONFailure where cancellation.isCancellation {}
                return progress
            }
        }
        let observed = try await task.value
        #expect(observed >= threshold && observed < totalWork)
        let replay = try result.outputReport(limits: limits)
        #expect(replay.result == baseline.result && replay.statistics == baseline.statistics)
        print("D02_OUTPUT_CANCELLATION phase=\(phase) progress=\(observed) total=\(totalWork) terminal=1 replay=1")
    }
}
