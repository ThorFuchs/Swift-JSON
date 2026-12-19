// SPDX-License-Identifier: Apache-2.0
import JSON

extension JSONValidationResult {
    /// Builds flag or basic Draft 2020-12 output from the diagnostics actually collected.
    ///
    /// Flag-only results cannot be upgraded to invent basic errors. Basic output preserves
    /// `diagnosticsComplete`; output construction is separately bounded.
    /// - Throws: Output-unavailable, resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - style: The requested rendering or output format.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func output(_ style: JSONValidationOutput? = nil, limits: JSONLimits = .balanced) throws -> JSON {
        try outputReport(style,limits: limits).result
    }
    /// Builds bounded validation output with successful output-construction accounting.
    ///
    /// - Returns: Flag/basic JSON and counts. It does not re-evaluate the instance.
    /// - Throws: Output-unavailable, resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - style: The requested rendering or output format.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func output(_ style: JSONValidationOutput? = nil, limits: JSONLimits = .balanced, statistics: inout JSONOperationStatistics) throws -> JSON {
        let report = try outputReport(style, limits: limits)
        statistics = report.statistics
        return report.result
    }
    /// Builds bounded validation output with successful output-construction accounting.
    ///
    /// - Returns: Flag/basic JSON and counts. It does not re-evaluate the instance.
    /// - Throws: Output-unavailable, resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - style: The requested rendering or output format.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    package func outputReport(_ style: JSONValidationOutput? = nil, limits: JSONLimits = .balanced) throws -> JSONOperationReport<JSON> {
        var meter = try JSONWorkMeter(limits: limits,domain: .core)
        let selected = style ?? outputStyle
        guard selected == .flag || outputStyle == .basic else { throw JSONSchemaEvaluationFailure(.outputUnavailable) }
        let value = try JSONValidationOutputAdapter.make(self,style: selected,meter: &meter)
        var cursor = JSONWritingCursor(value: value,options: .init())
        while try cursor.next(meter: &meter) != nil { try meter.work(); try meter.charge(.outputBytes) }
        return .init(result: value,statistics: meter.statistics())
    }
}

private enum JSONValidationOutputAdapter {
    static func boolean(_ value: Bool,meter: inout JSONWorkMeter) throws -> JSON {
        try meter.work(); try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node); return .boolean(value)
    }
    static func string(_ value: String,meter: inout JSONWorkMeter) throws -> JSON {
        for _ in value.utf8 { try meter.work(); try meter.charge(.diagnosticBytes) }
        try JSONAdmission.text(value,meter: &meter,owned: true)
        try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node); return .string(value)
    }
    static func member(_ key: String,_ value: JSON,to members: inout [JSONMember],meter: inout JSONWorkMeter) throws {
        try meter.work(); try meter.require(.objectMembers,UInt64(members.count)+1)
        for _ in key.utf8 { try meter.work(); try meter.charge(.diagnosticBytes) }
        try JSONAdmission.text(key,key: true,meter: &meter,owned: true)
        try meter.retain(JSONLogicalWeights.member)
        members.append(.init(try JSONKey(key,meter: &meter),value: value))
    }
    static func object(_ members: [JSONMember],depth: UInt64,meter: inout JSONWorkMeter) throws -> JSON {
        try meter.require(.maxDepth,depth); try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node)
        return .object(try JSONObject.indexed(admitted: members, meter: &meter))
    }
    static func array(_ values: [JSON],meter: inout JSONWorkMeter) throws -> JSON {
        try meter.require(.maxDepth,2); try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node); return .array(values)
    }
    static func location(instance: JSONPointer,keyword: JSONPointer,absolute: JSONSchemaURI?,valid: Bool,meter: inout JSONWorkMeter) throws -> [JSONMember] {
        var members: [JSONMember] = []
        try member("valid",boolean(valid,meter: &meter),to: &members,meter: &meter)
        try member("keywordLocation",string(keyword.encodedString(meter: &meter),meter: &meter),to: &members,meter: &meter)
        try member("instanceLocation",string(instance.encodedString(meter: &meter),meter: &meter),to: &members,meter: &meter)
        if let absolute { try member("absoluteKeywordLocation",string(absolute.string,meter: &meter),to: &members,meter: &meter) }
        return members
    }
    static func make(_ result: JSONValidationResult,style: JSONValidationOutput,meter: inout JSONWorkMeter) throws -> JSON {
        var root: [JSONMember] = []
        try member("valid",boolean(result.isValid,meter: &meter),to: &root,meter: &meter)
        if style == .flag { return try object(root,depth: 1,meter: &meter) }
        try member("keywordLocation",string("",meter: &meter),to: &root,meter: &meter)
        try member("instanceLocation",string("",meter: &meter),to: &root,meter: &meter)
        try member("diagnosticsComplete",boolean(result.diagnosticsComplete,meter: &meter),to: &root,meter: &meter)
        var values: [JSON] = []
        if result.isValid {
            try meter.require(.annotationEntries,UInt64(result.annotations.count))
            for annotation in result.annotations {
                try meter.charge(.annotationEntries)
                try meter.work(); try meter.require(.arrayItems,UInt64(values.count)+1); try meter.retain(JSONLogicalWeights.arraySlot)
                var members = try location(instance: annotation.instanceLocation,keyword: annotation.keywordLocation,absolute: annotation.absoluteKeywordLocation,valid: true,meter: &meter)
                var annotationCursor = JSONWritingCursor(value: annotation.value,options: .init())
                while try annotationCursor.next(meter: &meter) != nil { try meter.work(); try meter.charge(.annotationBytes) }
                try JSONAdmission.value(annotation.value,meter: &meter,owned: true,depth: 3)
                try member("annotation",annotation.value,to: &members,meter: &meter)
                values.append(try object(members,depth: 3,meter: &meter))
            }
            try member("annotations",array(values,meter: &meter),to: &root,meter: &meter)
        } else {
            try meter.require(.issues,UInt64(result.issues.count))
            for issue in result.issues {
                try meter.charge(.issues)
                try meter.work(); try meter.require(.arrayItems,UInt64(values.count)+1); try meter.retain(JSONLogicalWeights.arraySlot)
                var members = try location(instance: issue.instanceLocation,keyword: issue.keywordLocation,absolute: issue.absoluteKeywordLocation,valid: false,meter: &meter)
                try member("error",string(issue.keyword.string.isEmpty ? "false schema" : issue.keyword.string,meter: &meter),to: &members,meter: &meter)
                values.append(try object(members,depth: 3,meter: &meter))
            }
            try member("errors",array(values,meter: &meter),to: &root,meter: &meter)
        }
        return try object(root,depth: 1,meter: &meter)
    }
}

/// Immutable captured Detailed diagnostics. No public initializer can forge
/// a verdict, a coordinate, an occurrence, or a completeness claim.
///
/// The semantic evaluation has already completed. Materialization is a
/// separate bounded operation; it never validates the schema again.
public struct JSONDetailedValidationResult: Sendable {
    /// The completed semantic verdict, independent of diagnostic capacity.
    public let isValid: Bool
    /// Whether all relevant requested diagnostics were retained.
    public let diagnosticsComplete: Bool
    private let fragment: JSONDetailedFragment

    package init(fragment: JSONDetailedFragment) {
        self.fragment = fragment
        isValid = fragment.isValid
        diagnosticsComplete = fragment.diagnosticsComplete
    }

    /// Builds condensed Detailed output with actual occurrence coordinates.
    ///
    /// The root is preserved; complete payload-free unary wrappers collapse.
    /// A partial tree preserves its surviving evidence and reports incompleteness.
    /// Rendering exhaustion always throws rather than silently truncating JSON.
    /// - Parameter limits: Finite independent output-construction budgets.
    /// - Returns: Exact JSON in the Draft 2020-12 Detailed output shape.
    /// - Throws: Resource or configuration failure, cancellation, or internal invariant failure.
    public func output(limits: JSONLimits = .balanced) throws -> JSON {
        try outputReport(limits: limits).result
    }

    /// Builds the same output and reports bounded materialization work.
    ///
    /// outputBytes is the exact byte count of the default compact JSON writer,
    /// not of every possible later formatting or serialization policy.
    /// - Parameter limits: Finite independent output-construction budgets.
    /// - Throws: Resource or configuration failure, cancellation, or internal invariant failure.
    /// - Parameter statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    public func output(limits: JSONLimits = .balanced, statistics: inout JSONOperationStatistics) throws -> JSON {
        let report = try outputReport(limits: limits)
        statistics = report.statistics
        return report.result
    }
    /// Builds the same output and reports bounded materialization work.
    ///
    /// outputBytes is the exact byte count of the default compact JSON writer,
    /// not of every possible later formatting or serialization policy.
    /// - Parameter limits: Finite independent output-construction budgets.
    /// - Throws: Resource or configuration failure, cancellation, or internal invariant failure.
    package func outputReport(limits: JSONLimits = .balanced) throws -> JSONOperationReport<JSON> {
        try JSONFailure.checkCancellation()
        try limits.validate()
        var meter = try JSONWorkMeter(limits: limits,domain: .core)
        let value = try materializeDetailed(meter: &meter)
        return .init(result: value,statistics: meter.statistics())
    }

    // The single production materialization path. A package qualification
    // caller may borrow its own core meter with the existing invocation-local
    // checkpoint observer. No public hook, separate renderer or budget reset.
    package func materializeDetailed(meter: inout JSONWorkMeter) throws -> JSON {
        let value = try JSONValidationOutputAdapter.detailed(fragment,meter: &meter)
        var cursor = JSONWritingCursor(value: value,options: .init())
        while try cursor.next(meter: &meter) != nil { try meter.work(); try meter.charge(.outputBytes) }
        try meter.checkpoint()
        return value
    }
}

private extension JSONValidationOutputAdapter {
    struct DetailedFrame {
        let index: Int
        let depth: UInt64
        var next = 0
        var children: [JSON] = []
    }

    static func checkedUnit(_ index: Int, in fragment: JSONDetailedFragment,
                            meter: inout JSONWorkMeter) throws -> JSONDetailedFragment.Unit {
        try meter.work()
        guard fragment.units.indices.contains(index) else { throw JSONSchemaEvaluationFailure(.backend) }
        let unit = fragment.units[index]
        guard !unit.retired, !unit.omitted, unit.valid == fragment.isValid else {
            throw JSONSchemaEvaluationFailure(.backend)
        }
        return unit
    }

    // Follow unary structural chains without allocating an intermediate tree.
    // Index zero is never passed here: root coordinates always survive.
    static func condensed(_ index: Int, in fragment: JSONDetailedFragment,
                          meter: inout JSONWorkMeter) throws -> Int {
        var current = index
        while true {
            guard current != 0 else { throw JSONSchemaEvaluationFailure(.backend) }
            let unit = try checkedUnit(current,in: fragment,meter: &meter)
            guard unit.complete, unit.errorKeyword == nil, unit.annotation == nil,
                  unit.children.count == 1 else { return current }
            current = unit.children[0]
        }
    }

    static func pointerMember(_ key: String, _ pointer: JSONPointer,
                              to members: inout [JSONMember], meter: inout JSONWorkMeter) throws {
        try meter.require(.pointerTokens,UInt64(pointer.tokens.count))
        let encoded = try pointer.encodedString(meter: &meter)
        // The encoded buffer is already reserved by encodedString. The common
        // string constructor admits its output ownership before scratch retirement.
        try member(key,string(encoded,meter: &meter),to: &members,meter: &meter)
        try meter.release(UInt64(encoded.utf8.count))
    }

    static func detailedObject(_ frame: DetailedFrame, in fragment: JSONDetailedFragment,
                               meter: inout JSONWorkMeter) throws -> JSON {
        let unit = try checkedUnit(frame.index,in: fragment,meter: &meter)
        var members: [JSONMember] = []
        try member("valid",boolean(unit.valid,meter: &meter),to: &members,meter: &meter)
        try pointerMember("keywordLocation",unit.keywordLocation,to: &members,meter: &meter)
        try pointerMember("instanceLocation",unit.instanceLocation,to: &members,meter: &meter)
        try member("absoluteKeywordLocation",string(unit.absoluteKeywordLocation.string,meter: &meter),to: &members,meter: &meter)
        if frame.index == 0 {
            try member("diagnosticsComplete",boolean(fragment.diagnosticsComplete,meter: &meter),to: &members,meter: &meter)
        }
        if let key = unit.errorKeyword {
            guard !unit.valid, unit.annotation == nil else { throw JSONSchemaEvaluationFailure(.backend) }
            try meter.charge(.issues)
            try member("error",string(key.string.isEmpty ? "false schema" : key.string,meter: &meter),to: &members,meter: &meter)
        }
        if let value = unit.annotation {
            guard unit.valid else { throw JSONSchemaEvaluationFailure(.backend) }
            try meter.charge(.annotationEntries)
            var cursor = JSONWritingCursor(value: value,options: .init())
            while try cursor.next(meter: &meter) != nil { try meter.work(); try meter.charge(.annotationBytes) }
            // The payload sits directly inside this output object. Admission
            // includes every nested container, value, key and exact number.
            try JSONAdmission.value(value,meter: &meter,owned: true,depth: frame.depth)
            try member("annotation",value,to: &members,meter: &meter)
        }
        // A payload and surviving children may coexist at an actual keyword.
        // An empty/incomplete root still has the corresponding collection.
        if !frame.children.isEmpty || (unit.errorKeyword == nil && unit.annotation == nil) {
            _ = try meter.adding(.maxDepth,frame.depth,1)
            try meter.require(.arrayItems,UInt64(frame.children.count))
            try meter.charge(.nodes); try meter.retain(JSONLogicalWeights.node)
            try member(unit.valid ? "annotations" : "errors",.array(frame.children),to: &members,meter: &meter)
        }
        return try object(members,depth: frame.depth,meter: &meter)
    }

    // Iterative lazy postorder: only one pending frame per actual output depth.
    // Stack reservation is retained at its logical high water until the stack
    // is abandoned; each final child slot is admitted before append.
    static func detailed(_ fragment: JSONDetailedFragment,meter: inout JSONWorkMeter) throws -> JSON {
        guard !fragment.units.isEmpty else { throw JSONSchemaEvaluationFailure(.backend) }
        try meter.require(.maxDepth,1)
        try meter.retain(JSONLogicalWeights.frame)
        var stack = [DetailedFrame(index: 0,depth: 1)]
        var highWater = 1
        while !stack.isEmpty {
            try meter.work()
            var frame = stack.removeLast()
            let unit = try checkedUnit(frame.index,in: fragment,meter: &meter)
            if frame.next < unit.children.count {
                let child = try condensed(unit.children[frame.next],in: fragment,meter: &meter)
                try meter.require(.arrayItems,UInt64(frame.children.count)+1)
                let depth = try meter.adding(.maxDepth,frame.depth,2)
                frame.next += 1
                stack.append(frame)
                if stack.count == highWater {
                    try meter.retain(JSONLogicalWeights.frame)
                    highWater += 1
                }
                stack.append(.init(index: child,depth: depth))
                continue
            }
            let value = try detailedObject(frame,in: fragment,meter: &meter)
            if stack.isEmpty {
                stack = []
                try meter.release(UInt64(highWater)*JSONLogicalWeights.frame)
                return value
            }
            try meter.retain(JSONLogicalWeights.arraySlot)
            stack[stack.count-1].children.append(value)
        }
        throw JSONSchemaEvaluationFailure(.backend)
    }
}
