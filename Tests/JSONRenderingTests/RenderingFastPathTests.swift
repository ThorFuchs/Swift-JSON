// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONRendering

/// Holds the bulk rendering paths to the byte-wise rules they replace.
@Suite struct RenderingFastPathTests {
    @Test func protectedScalarFastPathMatchesFullRuleForEveryScalar() {
        var mismatches: [UInt32] = []
        for value in UInt32(0)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            if JSONHTMLDisplay.protected(scalar) != JSONHTMLDisplay.slowProtected(scalar) { mismatches.append(value) }
        }
        #expect(mismatches.isEmpty)
    }

    /// The span markup the per-byte writing cursor produced before the bulk path.
    private func cursorHighlighted(_ value: JSON, options: JSONWritingOptions) throws -> [UInt8] {
        var meter = try JSONWorkMeter(limits: JSONHTMLLimits().core, domain: .writing)
        var output = JSONHTMLDocumentBuffer(limits: JSONHTMLLimits())
        var cursor = JSONWritingCursor(value: value, options: options)
        var active: JSONWritingTokenKind?
        while let token = try cursor.nextToken(meter: &meter) {
            if token.kind != active {
                if let active, active != .whitespace { try output.append("</span>", meter: &meter) }
                if token.kind != .whitespace { try output.append("<span class=\"\(token.kind.rawValue)\">", meter: &meter) }
                active = token.kind
            }
            try output.escaped(token.byte, meter: &meter)
        }
        if let active, active != .whitespace { try output.append("</span>", meter: &meter) }
        return output.bytes
    }
    private func bulkHighlighted(_ value: JSON, options: JSONWritingOptions) throws -> [UInt8] {
        var meter = try JSONWorkMeter(limits: JSONHTMLLimits().core, domain: .writing)
        var output = JSONHTMLDocumentBuffer(limits: JSONHTMLLimits())
        try JSONHTMLRenderer().highlighted(value, options: options, output: &output, meter: &meter)
        return output.bytes
    }

    @Test func highlightedSpansMatchCursorTokenKinds() throws {
        let sources = [
            #"{"a":[1,-2.5e-3,true,false,null,"x\"y\\z<&>'"],"b":{},"c":[],"d":{"e":{"f":[[],{}]}}}"#,
            #"[{"k":"v","k2":[{"nested":"tru"}]},"\u0001\u001f",0,1E+30,-0]"#,
            #""top-level \"string\"""#,
            "true", "null", "-12345678901234567890.5",
            #"{"z":1,"a":2,"日本":"🦊","é":"ß","":""}"#,
        ]
        let optionSets: [JSONWritingOptions] = [
            .init(), .init(indentation: 2), .init(indentation: 0), .init(indentation: 4, keyOrder: .scalar),
            .init(numberStyle: .preserved), .init(indentation: 1, keyOrder: .scalar, numberStyle: .preserved, indentationUnit: .tabs),
        ]
        for source in sources {
            let value = try JSONParser().parse(source)
            for options in optionSets {
                let expected = try cursorHighlighted(value, options: options)
                let actual = try bulkHighlighted(value, options: options)
                #expect(String(decoding: actual, as: UTF8.self) == String(decoding: expected, as: UTF8.self), "\(source)")
            }
        }
    }

    @Test func decimalDigitsMatchDescription() throws {
        for value: UInt64 in [0, 1, 9, 10, 99, 100, 12_345, 1_000_000, UInt64(Int64.max), .max, 9_999_999_999_999_999_999] {
            var meter = try JSONWorkMeter(limits: JSONHTMLLimits().core, domain: .writing)
            var output = JSONHTMLDocumentBuffer(limits: JSONHTMLLimits())
            try output.decimal(value, meter: &meter)
            #expect(String(decoding: output.bytes, as: UTF8.self) == String(value))
        }
    }
}
