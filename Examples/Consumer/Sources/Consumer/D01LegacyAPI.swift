// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

// Compiled by an independent SwiftPM consumer: D01 must not add a case to
// the existing output enum or replace the exact old initializer signature.
func runD01LegacyAPICheck() {
    func styleName(_ style: JSONValidationOutput) -> String {
        switch style {
        case .flag: return "flag"
        case .basic: return "basic"
        }
    }
    let original: (JSONLimits, Bool, JSONValidationOutput, JSONValidationDiagnosticPolicy, Bool) -> JSONSchemaOptions = JSONSchemaOptions.init
    let flag = original(.balanced, false, .flag, .complete, false)
    let basic = original(.balanced, false, .basic, .bestEffort, true)
    precondition(styleName(flag.output) == "flag" && styleName(basic.output) == "basic")
    precondition(!flag.collectAnnotations && basic.collectAnnotations)
}

func runD01DetailedAPICheck() throws {
    let schema = try JSONParser().parse(#"{"allOf":[{"type":"number"},{"const":5}]}"#)
    let plan = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(schema, statistics: &statistics) }.result
    let validator = JSONSchemaValidator(options: .init(output: .flag))
    let detailed: JSONDetailedValidationResult = try validator.validateDetailed(.null,against: plan)
    requireSendable(detailed)
    precondition(!detailed.isValid && detailed.diagnosticsComplete)
    let evaluated = try JSONOperationReport.collecting { statistics in try validator.validateDetailed(.null,against: plan, statistics: &statistics) }
    requireSendable(evaluated)
    precondition(evaluated.statistics[.nodes] == 1)
    let report = try JSONOperationReport.collecting { statistics in try detailed.output(statistics: &statistics) }
    let bytes = try JSONWriter().write(report.result)
    precondition(report.statistics[.outputBytes] == UInt64(bytes.count))
    let root = report.result.objectValue!
    precondition(root["errors"]?.arrayValue?.count == 1)
    precondition(root["errors"]?.arrayValue?.first?.objectValue?["keywordLocation"] == .string("/allOf"))
    var limits = JSONLimits.balanced
    limits[.outputBytes] = UInt64(bytes.count)
    let exact = try detailed.output(limits: limits)
    precondition(exact == report.result)
    limits[.outputBytes] -= 1
    do {
        _ = try detailed.output(limits: limits)
        fatalError("Detailed output budget was not enforced")
    } catch let failure as JSONFailure {
        precondition(failure.resource?.metric == .outputBytes)
    }
    let legacy = try validator.validate(.null,against: plan)
    precondition(!legacy.isValid && legacy.issues.isEmpty && legacy.outputStyle == .flag)
    print("JSONSCHEMA_DETAILED_PUBLIC_CONSUMER passed verdict=1 grouped_errors=2 exact_output_bytes=1 legacy_flag=1")
}
