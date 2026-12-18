// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONSchema

public enum ReadinessFailure: Error { case expectation(String) }
private func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw ReadinessFailure.expectation(message) }
}
public struct VectorOutcome: Codable, Sendable {
    public let id: String
    public let selectedDefinition: String
    public let expected: Bool
    public let actual: Bool
    public let evaluationWork: UInt64
}
public struct ReadinessReceipt: Codable, Sendable {
    public let schemaVersion: Int
    public let status: String
    public let scope: String
    public let definitionCount: Int
    public let selectedDefinitions: [String]
    public let outcomes: [VectorOutcome]
    public let positiveCases: Int
    public let negativeCases: Int
    public let operationalErrors: Int
    public let checks: [String]
    public let cumulativeStages: [RemainingWork.Stage]
}
private func resource(_ name: String) throws -> [UInt8] {
    #if os(WASI)
    guard let command = CommandLine.arguments.first, command.hasPrefix("/") else {
        throw ReadinessFailure.expectation("Absolute command path required")
    }
    let path = URL(fileURLWithPath: command).deletingLastPathComponent()
        .appendingPathComponent("MCPReadiness_MCPReadinessKit.bundle/Resources").appendingPathComponent(name)
    #elseif os(Linux)
    // Linux resourceURL already selects the copied directory named Resources.
    let path = Bundle.module.bundleURL.appendingPathComponent("Resources").appendingPathComponent(name)
    #else
    let path = Bundle.module.resourceURL!.appendingPathComponent("Resources").appendingPathComponent(name)
    #endif
    return Array(try Data(contentsOf: path))
}
public func runReadiness() throws -> ReadinessReceipt {
    let frozen = try JSONParser().parse(resource("schema-2026-07-28.json"))
    let definitions = try frozen.requiredMember("$defs")
    try require(definitions.objectValue?.count == 155, "Frozen definition inventory changed")
    let vectors = try JSONParser().parse(resource("mcp-public-consumer-vectors.json")).requiredMember("cases").arrayValue!
    try require(vectors.count == 20, "Missing/zero/changed vector inventory")
    var plans: [String: CompiledJSONSchema] = [:], outcomes: [VectorOutcome] = []
    var checks: [String] = []
    for vector in vectors {
        let id = try vector.requiredMember("id").stringValue!
        let name = try vector.requiredMember("definition").stringValue!
        let text = try vector.requiredMember("instance_json").stringValue!
        let expected = try vector.requiredMember("expected_schema_valid").booleanValue!
        if plans[name] == nil {
            try require(definitions.objectValue?[name] != nil, "Missing selected definition")
            let wrapper = JSON.object(try JSONObject(members: [
                JSONMember("$schema", value: try frozen.requiredMember("$schema")),
                JSONMember("$defs", value: definitions),
                JSONMember("$ref", value: .string("#/$defs/"+name))
            ]))
            plans[name] = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(wrapper, registry: .empty, statistics: &statistics) }.result
        }
        let value = try JSONOperationReport.collecting { statistics in try JSONParser().parse(Array(text.utf8), statistics: &statistics) }.result
        let report = try JSONOperationReport.collecting { statistics in try JSONSchemaValidator(options: .init(output: .flag)).validate(value, against: plans[name]!, statistics: &statistics) }
        try require(report.result.isValid == expected, "Rooted verdict mismatch: "+id)
        outcomes.append(.init(id: id, selectedDefinition: name, expected: expected,
            actual: report.result.isValid, evaluationWork: report.statistics[.workUnits]))
        if id == "mcp-discover-large-exact-integer" || id == "mcp-discover-integer-exponent" {
            let number = try value.requiredMember("id").numberValue!
            try require(number == JSONNumber(parsing: "9007199254740993") && number.isInteger, "Rounded request ID")
            try require(number.originalLexeme == (id.hasSuffix("exponent") ? "9.007199254740993e15" : "9007199254740993"), "Original lexeme lost")
            let preserved = try JSONWriter(options: .init(numberStyle: .preserved)).write(value)
            let reparsed = try JSONParser().parse(preserved).requiredMember("id").numberValue!
            try require(reparsed.originalLexeme == number.originalLexeme, "Preserved lexical write changed ID")
            checks.append(id+": exact equality, integrality, preserved lexical write")
        }
        if id == "mcp-discover-beyond-machine-integer" {
            try require(try value.requiredMember("id") == .number(JSONNumber(parsing: "90071992547409931234567890123456789")), "Large ID changed")
            checks.append(id+": exact beyond UInt64")
        }
        if id == "mcp-discover-string-id" {
            try require(try value.requiredMember("id") == .string("e\u{301}") && value.requiredMember("id") != .string("é"), "Scalar string changed")
            checks.append(id+": distinct scalar string")
        }
        if id == "mcp-discover-scalar-distinct-unknown-metadata" {
            let annotation = try JSONPointer(parsing: "/params/_meta/org.example~1annotation").resolve(in: value)
            try require(annotation.objectValue?.count == 2 && annotation.objectValue?["é"] == "composed" && annotation.objectValue?["e\u{301}"] == "decomposed", "Scalar metadata keys collapsed")
            try require(try JSONParser().parse(JSONWriter().write(value)) == value, "Raw write/read changed metadata")
            checks.append(id+": both exact keys survive round trip")
        }
        if id == "mcp-tool-schema-and-annotation" {
            let raw = try value.requiredMember("inputSchema")
            try require(try raw == JSONParser().parse(resource("synthetic-tool-input-schema.json")), "Raw tool schema changed")
            let document = try JSONSchemaDocument(raw)
            let view = try JSONOperationReport.collecting { statistics in try document.node(at: JSONPointer(parsing: "/properties/value"), statistics: &statistics) }
            try require(view.result.declaredAnnotations.presence(of: "x-mcp-header") == .value("Value"), "Unknown declaration annotation lost")
            try require(try value.requiredMember("_meta").presence(of: "org.example/privateAnnotation") == .null, "Explicit null became absent")
            try require(try value.presence(of: "description") == .absent, "Absent field invented")
            let tool = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(raw, statistics: &statistics) }.result
            try require(try JSONSchemaValidator().validate(JSONParser().parse(#"{"value":"ok"}"#), against: tool).isValid, "Tool positive failed")
            for invalid in [#"{}"#, #"{"value":null}"#, #"{"value":"ok","extra":1}"#] {
                try require(try !JSONSchemaValidator().validate(JSONParser().parse(invalid), against: tool).isValid, "Tool negative passed")
            }
            checks.append(id+": raw schema, unknown annotation, presence, positive + three negatives")
        }
    }
    var operationalErrors = 0
    do {
        _ = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(JSONParser().parse(#"{"$ref":"https://unavailable.invalid/offline"}"#), statistics: &statistics) }
        throw ReadinessFailure.expectation("Unavailable reference compiled")
    } catch is JSONSchemaCompilationFailure { operationalErrors += 1 }
    var finite = JSONLimits.balanced; finite[.evaluationWorkUnits] = 1
    do {
        _ = try JSONSchemaValidator(options: .init(limits: finite)).validate(.null, against: plans["DiscoverRequest"]!)
        throw ReadinessFailure.expectation("Evaluation escaped finite ceiling")
    } catch let failure as JSONFailure {
        try require(failure.category == .resource, "Operational failure became invalidity")
        operationalErrors += 1
    }
    checks.append("unavailable offline reference and finite evaluation throw operational errors")
    let account = try runCumulativeOperation(limits: .balanced)
    let positive = outcomes.filter(\.actual).count
    return .init(schemaVersion: 1, status: "passed", scope: "Public JSON/JSONSchema integration; no MCP protocol/server conformance claim",
        definitionCount: 155, selectedDefinitions: plans.keys.sorted(), outcomes: outcomes,
        positiveCases: positive, negativeCases: outcomes.count-positive, operationalErrors: operationalErrors,
        checks: checks, cumulativeStages: account.stages)
}

public func runCumulativeOperation(limits: JSONLimits) throws -> RemainingWork {
    var account = try RemainingWork(limits: limits)
    let raw = try account.perform("parse schema") { limits in try JSONOperationReport.collecting { statistics in try JSONParser(options: .init(limits: limits)).parse(Array(#"{"type":"integer","minimum":9007199254740993}"#.utf8), statistics: &statistics) } }
    let plan = try account.perform("admit and compile raw schema") { limits in try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler(options: .init(limits: limits)).compile(raw, registry: .empty, statistics: &statistics) } }
    let instance = try account.perform("parse instance") { limits in try JSONOperationReport.collecting { statistics in try JSONParser(options: .init(limits: limits)).parse(Array("9.007199254740993e15".utf8), statistics: &statistics) } }
    let result = try account.perform("evaluate") { limits in try JSONOperationReport.collecting { statistics in try JSONSchemaValidator(options: .init(limits: limits, output: .flag)).validate(instance, against: plan, statistics: &statistics) } }
    try require(result.isValid, "Composed operation returned false")
    _ = try account.perform("write") { limits in try JSONOperationReport.collecting { statistics in try JSONWriter(options: .init(limits: limits)).write(instance, statistics: &statistics) } }
    return account
}
