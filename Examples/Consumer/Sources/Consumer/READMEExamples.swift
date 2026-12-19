// SPDX-License-Identifier: Apache-2.0
// Compiled README examples; checked by the documentation lane.
import JSON
import JSONPath
import JSONSchema
import JSONBridges
import JSONValueDSL
import JSONSchemaDSL
import Foundation
import JSONSchemaExamples
import JSONPatch
import JSONStreaming
import JSONRendering
import JSONInspection

func inspectArray<Source: AsyncSequence>(_ source: Source) async throws -> UInt64
where Source.Element == JSONByteChunk {
    var elements: UInt64 = 0
    var completed = false
    for try await event in JSONTopLevelArraySequence(source) {
        switch event {
        case .element(let index, _):
            precondition(index == elements)
            elements += 1
        case .documentCompleted(let summary):
            precondition(summary.records == elements)
            completed = true
        }
    }
    precondition(completed)
    return elements
}

func runREADMEExamples() throws {
    let queryRoot = try JSONParser().parse(#"{"items":[{"n":12},{"n":8},{"n":15}]}"#)
    let queryPlan = try JSONPathCompiler().compile("$.items[?@.n >= 10].n")
    let queryReport = try JSONOperationReport.collecting { statistics in try JSONPathEvaluator().evaluate(queryRoot, using: queryPlan, statistics: &statistics) }
    precondition(queryReport.result.map(\.normalizedPath) == ["$['items'][0]['n']", "$['items'][2]['n']"])

    let diagnosticSchema = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(
        JSONParser().parse(#"{"properties":{"count":{"type":"number"}}}"#), statistics: &statistics) }.result
    let diagnosticReport = try JSONOperationReport.collecting { statistics in try JSONSchemaValidator().validateDetailed(
        JSONParser().parse(#"{"count":"bad"}"#), against: diagnosticSchema, statistics: &statistics) }
    let diagnosticOutput = try JSONOperationReport.collecting { statistics in try diagnosticReport.result.output(statistics: &statistics) }
    let diagnosticBytes = try JSONWriter().write(diagnosticOutput.result)
    precondition(!diagnosticReport.result.isValid && diagnosticReport.result.diagnosticsComplete)
    precondition(diagnosticOutput.result.objectValue?["valid"] == .boolean(false))
    precondition(diagnosticOutput.statistics[.outputBytes] == UInt64(diagnosticBytes.count))

    var integerWriting = JSONWritingOptions(numberStyle: .preserved)
    integerWriting.writesPlainConstructedIntegers = true
    let constructedInteger = JSON.number(JSONNumber(integer: 60_000))
    let plainText = try JSONWriter(options: integerWriting).writeString(constructedInteger)
    precondition(plainText == "60000")

    let quick = try JSON.parse(#"{"n":9007199254740993,"note":null}"#)
    let quickCount = try quick.read { try $0["n"].requiredInteger(as: UInt64.self) }
    precondition(quickCount == 9_007_199_254_740_993)
    let quickDecimal = try JSON.number(parsing: "0.1")
    precondition(quickDecimal.numberValue != nil)

    let bridgeCount: UInt64 = 9_007_199_254_740_993
    let bridgeNumber = JSONNumber(integer: bridgeCount) // Trusted, unmetered integer construction.
    let bridgeRecovered = try UInt64(jsonNumber: bridgeNumber)
    precondition(bridgeRecovered == bridgeCount)
    let bridgeTenth = try JSONNumber(parsing: "0.1")
    let bridgeRounded = try Double(jsonNumber: bridgeTenth, policy: .rounded)
    precondition(bridgeRounded == 0.1)

    let foundationGraph = try JSONSerialization.jsonObject(with: Data(#"{"ok":true,"n":1}"#.utf8))
    let bridged = try JSON(foundationObject: foundationGraph)
    precondition(bridged["ok"] == true && bridged["n"] == 1)
    let serialized = try JSONSerialization.data(withJSONObject: bridged.foundationObject())
    let reparsed = try JSON.parse(serialized)
    precondition(reparsed == bridged)

    let authoredTenth = try JSONNumber(parsing: "0.1")
    let authoredJSON = try JSON.makeObject {
        JSONField("amount", exactNumber: authoredTenth)
        JSONField.array("nested") { JSONElement.array { JSONElement(1); JSONElement(2) } }
    }
    let authoredSchema = try JSONObjectSchema {
        JSONProperty("amount", required: true) { JSONNumberSchema().minimum(authoredTenth) }
    }
    .document()
    let authoredPlan = try JSONSchemaCompiler().compile(authoredSchema)
    let authoredResult = try JSONSchemaValidator().validate(authoredJSON, against: authoredPlan)
    precondition(authoredResult.isValid)

    let parser = JSONParser()
    let value = try parser.parse(#"{"count":9007199254740993,"note":null}"#)
    let count = try JSONPointer(parsing: "/count").resolve(in: value)
    let exact = try count.numberValue!.integer(as: Int64.self)
    precondition(exact == 9_007_199_254_740_993)

    let encoded = try JSONWriter().write(value)
    let roundTrip = try parser.parse(encoded)
    precondition(roundTrip == value)

    let note = try value.presence(of: "note")
    let missing = try value.presence(of: "missing")
    precondition(note == .null)
    precondition(missing == .absent)

    let keys = try JSONObject(members: [
        JSONMember("\u{e9}", value: 1),
        JSONMember("e\u{301}", value: 2)
    ])
    precondition(keys.count == 2)

    struct Reading: Codable, Equatable {
        let count: UInt64
        let label: String
    }

    let reading = Reading(count: 9_007_199_254_740_993, label: "sensor")
    let bytes = try JSONWriter().encode(reading)
    let decoded = try JSONParser().decode(Reading.self, from: bytes)
    precondition(decoded == reading)

    let scoped = try JSONOperationReport.collecting { statistics in try value.read(statistics: &statistics) { root in
        let exactCount = try root["count"].requiredInteger(as: UInt64.self)
        let optionalNote = try root.stringPresence(of: "note")
        return (exactCount, optionalNote)
    } }
    precondition(scoped.result.0 == 9_007_199_254_740_993)
    precondition(scoped.result.1 == .null)
    precondition(scoped.statistics[.workUnits] > 0)

    let payload = try JSONCodablePayload(preserving: value)
    let transported = try PropertyListEncoder().encode(payload)
    let restored = try PropertyListDecoder().decode(JSONCodablePayload.self, from: transported)
    let restoredValue = try restored.value()
    precondition(restoredValue == value)

    let schema = try JSONSchemaDocument(parser.parse(
        #"{"type":"object","properties":{"count":{"type":"integer"}},"required":["count"]}"#
    ))
    let plan = try JSONSchemaCompiler().compile(schema)
    let result = try JSONSchemaValidator().validate(value, against: plan)
    precondition(result.isValid)

    let output = try result.output()
    precondition(output.objectValue?["valid"] == true)

    let exampleSchema = try JSONSchemaDocument(JSONParser().parse(
        #"{"type":"integer","minimum":9007199254740993}"#
    ))
    let exampleGenerator = try JSONSchemaExampleGenerator(document: exampleSchema)
    let schemaExample = try exampleGenerator.generate(seed: 42, profile: .minimal)
    let exampleMinimum = try JSONNumber(parsing: "9007199254740993")
    precondition(schemaExample.validation.isValid)
    precondition(schemaExample.value.numberValue == exampleMinimum)
    precondition(schemaExample.statistics[.evaluationWorkUnits] > 0)

    let patch = try JSONPatch(operations: [
        .replace(path: JSONPointer(parsing: "/count"), value: 42)
    ])
    let changed = try patch.applying(to: value)
    let expectedChange = try parser.parse(#"{"count":42,"note":null}"#)
    precondition(changed == .document(expectedChange))

    let merged = try JSONMergePatch(.null).applying(to: value)
    precondition(merged == .null)

    var limits = JSONLimits.conservative
    limits[.inputBytes] = 1_048_576
    limits[.workUnits] = 2_000_000
    let report = try JSONOperationReport.collecting { statistics in try JSONParser(options: .init(limits: limits))
        .parse(Array(#"{"ready":true}"#.utf8), statistics: &statistics) }
    precondition(report.result.objectValue?["ready"] == true)
    precondition(report.statistics[.workUnits] > 0)

    let valueForHTML = try JSONParser().parse(#"{"amount":9007199254740993,"note":"**Hello** $x_i^2$"}"#)
    let interactiveHTML = try JSONHTMLRenderReport.collecting { statistics in try JSONHTMLRenderer().render(valueForHTML, statistics: &statistics) }
    precondition(interactiveHTML.statistics.copyJSONBytes > 0)
    let staticHTML = try JSONHTMLRenderer(options: .init(
        layout: .structured, presentation: .formatted, valueProfile: .complete)
    ).render(valueForHTML)
    let syntaxHTML = try JSONHTMLRenderer(options: .init(
        layout: .syntax, presentation: .formatted)
    ).render(valueForHTML)

    let shapeSource = try JSON.parse(#"[{"name":"Ada","note":null},{"name":"Grace"},false]"#)
    let shapeReport = try JSONShapeInspector(document: JSONDocument(root: shapeSource))
        .inspectArray(sampling: .prefix(maximumRows: 2))
    precondition(shapeReport.result.rowCoverage == .prefix(examined: 2, total: 3))
    precondition(shapeReport.result.firstSeenColumns[1].explicitNull == 1)
    precondition(shapeReport.result.firstSeenColumns[1].missing == 1)
    precondition(shapeReport.statistics[.workUnits] > 0)
}
