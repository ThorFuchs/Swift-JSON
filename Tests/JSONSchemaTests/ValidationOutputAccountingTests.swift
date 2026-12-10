// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import Testing

@Test func validationOutputReportCountsExactDefaultWriterBytes() throws {
    let falsePlan = try JSONSchemaCompiler().compile(JSONSchemaDocument(false))
    let annotationPlan = try JSONSchemaCompiler().compileWithReport(JSONParser().parse(#"{"title":"é\n😀","default":{"a":[1,null]}}"#)).result
    let invalid = try JSONSchemaValidator().validate(.null, against: falsePlan)
    let valid = try JSONSchemaValidator(options: .init(collectAnnotations: true)).validate(.null, against: annotationPlan)
    for result in [invalid, valid] {
        for style in [JSONValidationOutput.flag, .basic] {
            let report = try result.outputWithReport(style)
            let actual = UInt64(try JSONWriter().write(report.result).count)
            #expect(actual > 0)
            print("D01_L01 actual=\(actual) reported=\(report.statistics[.outputBytes])")
            #expect(report.statistics[.outputBytes] == actual)
            var limits = JSONLimits.balanced; limits[.outputBytes] = actual
            let exact = try result.outputWithReport(style, limits: limits)
            #expect(exact.result == report.result && exact.statistics == report.statistics)
            limits[.outputBytes] -= 1
            do { _ = try result.outputWithReport(style, limits: limits); Issue.record("output byte capacity bypassed") }
            catch let failure as JSONFailure { #expect(failure.resource?.metric == .outputBytes) }
        }
    }
}
