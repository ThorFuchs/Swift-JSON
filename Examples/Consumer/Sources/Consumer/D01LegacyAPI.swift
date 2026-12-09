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
