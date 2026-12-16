import JSON
import JSONSchema
import JSONSchemaDSL
import JSONValueDSL
// SPDX-License-Identifier: Apache-2.0
import Testing

@Suite struct StressTypeCheckTests {
    /// Compile-time fixture: 96 heterogeneously placed declarations without
    /// fixed-arity buildBlock overloads. No speed claim without proper profiling.
    @Test func prototypeWideSchemaAndValueBlocks() throws {
        let schema = try JSONObjectSchema {
            JSONProperty("field001") { JSONStringSchema() }
            JSONProperty("field002") { JSONStringSchema() }
            JSONProperty("field003") { JSONStringSchema() }
            JSONProperty("field004") { JSONStringSchema().minLength(4) }
            JSONProperty("field005") { JSONStringSchema() }
            JSONProperty("field006") { JSONStringSchema() }
            JSONProperty("field007") { JSONStringSchema() }
            JSONProperty("field008") { JSONStringSchema().minLength(1) }
            JSONProperty("field009") { JSONStringSchema() }
            JSONProperty("field010") { JSONStringSchema() }
            JSONProperty("field011") { JSONStringSchema() }
            JSONProperty("field012") { JSONStringSchema().minLength(5) }
            JSONProperty("field013") { JSONStringSchema() }
            JSONProperty("field014") { JSONStringSchema() }
            JSONProperty("field015") { JSONStringSchema() }
            JSONProperty("field016") { JSONStringSchema().minLength(2) }
            JSONProperty("field017") { JSONStringSchema() }
            JSONProperty("field018") { JSONStringSchema() }
            JSONProperty("field019") { JSONStringSchema() }
            JSONProperty("field020") { JSONStringSchema().minLength(6) }
            JSONProperty("field021") { JSONStringSchema() }
            JSONProperty("field022") { JSONStringSchema() }
            JSONProperty("field023") { JSONStringSchema() }
            JSONProperty("field024") { JSONStringSchema().minLength(3) }
            JSONProperty("field025") { JSONStringSchema() }
            JSONProperty("field026") { JSONStringSchema() }
            JSONProperty("field027") { JSONStringSchema() }
            JSONProperty("field028") { JSONStringSchema().minLength(0) }
            JSONProperty("field029") { JSONStringSchema() }
            JSONProperty("field030") { JSONStringSchema() }
            JSONProperty("field031") { JSONStringSchema() }
            JSONProperty("field032") { JSONStringSchema().minLength(4) }
            JSONProperty("field033") { JSONStringSchema() }
            JSONProperty("field034") { JSONStringSchema() }
            JSONProperty("field035") { JSONStringSchema() }
            JSONProperty("field036") { JSONStringSchema().minLength(1) }
            JSONProperty("field037") { JSONStringSchema() }
            JSONProperty("field038") { JSONStringSchema() }
            JSONProperty("field039") { JSONStringSchema() }
            JSONProperty("field040") { JSONStringSchema().minLength(5) }
            JSONProperty("field041") { JSONStringSchema() }
            JSONProperty("field042") { JSONStringSchema() }
            JSONProperty("field043") { JSONStringSchema() }
            JSONProperty("field044") { JSONStringSchema().minLength(2) }
            JSONProperty("field045") { JSONStringSchema() }
            JSONProperty("field046") { JSONStringSchema() }
            JSONProperty("field047") { JSONStringSchema() }
            JSONProperty("field048") { JSONStringSchema().minLength(6) }
            JSONProperty("field049") { JSONStringSchema() }
            JSONProperty("field050") { JSONStringSchema() }
            JSONProperty("field051") { JSONStringSchema() }
            JSONProperty("field052") { JSONStringSchema().minLength(3) }
            JSONProperty("field053") { JSONStringSchema() }
            JSONProperty("field054") { JSONStringSchema() }
            JSONProperty("field055") { JSONStringSchema() }
            JSONProperty("field056") { JSONStringSchema().minLength(0) }
            JSONProperty("field057") { JSONStringSchema() }
            JSONProperty("field058") { JSONStringSchema() }
            JSONProperty("field059") { JSONStringSchema() }
            JSONProperty("field060") { JSONStringSchema().minLength(4) }
            JSONProperty("field061") { JSONStringSchema() }
            JSONProperty("field062") { JSONStringSchema() }
            JSONProperty("field063") { JSONStringSchema() }
            JSONProperty("field064") { JSONStringSchema().minLength(1) }
            JSONProperty("field065") { JSONStringSchema() }
            JSONProperty("field066") { JSONStringSchema() }
            JSONProperty("field067") { JSONStringSchema() }
            JSONProperty("field068") { JSONStringSchema().minLength(5) }
            JSONProperty("field069") { JSONStringSchema() }
            JSONProperty("field070") { JSONStringSchema() }
            JSONProperty("field071") { JSONStringSchema() }
            JSONProperty("field072") { JSONStringSchema().minLength(2) }
            JSONProperty("field073") { JSONStringSchema() }
            JSONProperty("field074") { JSONStringSchema() }
            JSONProperty("field075") { JSONStringSchema() }
            JSONProperty("field076") { JSONStringSchema().minLength(6) }
            JSONProperty("field077") { JSONStringSchema() }
            JSONProperty("field078") { JSONStringSchema() }
            JSONProperty("field079") { JSONStringSchema() }
            JSONProperty("field080") { JSONStringSchema().minLength(3) }
            JSONProperty("field081") { JSONStringSchema() }
            JSONProperty("field082") { JSONStringSchema() }
            JSONProperty("field083") { JSONStringSchema() }
            JSONProperty("field084") { JSONStringSchema().minLength(0) }
            JSONProperty("field085") { JSONStringSchema() }
            JSONProperty("field086") { JSONStringSchema() }
            JSONProperty("field087") { JSONStringSchema() }
            JSONProperty("field088") { JSONStringSchema().minLength(4) }
            JSONProperty("field089") { JSONStringSchema() }
            JSONProperty("field090") { JSONStringSchema() }
            JSONProperty("field091") { JSONStringSchema() }
            JSONProperty("field092") { JSONStringSchema().minLength(1) }
            JSONProperty("field093") { JSONStringSchema() }
            JSONProperty("field094") { JSONStringSchema() }
            JSONProperty("field095") { JSONStringSchema() }
            JSONProperty("field096") { JSONStringSchema().minLength(5) }
        }
        .document()
        #expect((schema.raw.objectValue?["properties"]?.objectValue?.members.count) == (96))
        let doc = try JSON.makeObject {
            JSONField("field001", "value1")
            JSONField("field002", "value2")
            JSONField("field003", "value3")
            JSONField("field004", "value4")
            JSONField("field005", "value5")
            JSONField("field006", "value6")
            JSONField("field007", "value7")
            JSONField("field008", "value8")
            JSONField("field009", "value9")
            JSONField("field010", "value10")
            JSONField("field011", "value11")
            JSONField("field012", "value12")
            JSONField("field013", "value13")
            JSONField("field014", "value14")
            JSONField("field015", "value15")
            JSONField("field016", "value16")
            JSONField("field017", "value17")
            JSONField("field018", "value18")
            JSONField("field019", "value19")
            JSONField("field020", "value20")
            JSONField("field021", "value21")
            JSONField("field022", "value22")
            JSONField("field023", "value23")
            JSONField("field024", "value24")
            JSONField("field025", "value25")
            JSONField("field026", "value26")
            JSONField("field027", "value27")
            JSONField("field028", "value28")
            JSONField("field029", "value29")
            JSONField("field030", "value30")
            JSONField("field031", "value31")
            JSONField("field032", "value32")
            JSONField("field033", "value33")
            JSONField("field034", "value34")
            JSONField("field035", "value35")
            JSONField("field036", "value36")
            JSONField("field037", "value37")
            JSONField("field038", "value38")
            JSONField("field039", "value39")
            JSONField("field040", "value40")
            JSONField("field041", "value41")
            JSONField("field042", "value42")
            JSONField("field043", "value43")
            JSONField("field044", "value44")
            JSONField("field045", "value45")
            JSONField("field046", "value46")
            JSONField("field047", "value47")
            JSONField("field048", "value48")
            JSONField("field049", "value49")
            JSONField("field050", "value50")
            JSONField("field051", "value51")
            JSONField("field052", "value52")
            JSONField("field053", "value53")
            JSONField("field054", "value54")
            JSONField("field055", "value55")
            JSONField("field056", "value56")
            JSONField("field057", "value57")
            JSONField("field058", "value58")
            JSONField("field059", "value59")
            JSONField("field060", "value60")
            JSONField("field061", "value61")
            JSONField("field062", "value62")
            JSONField("field063", "value63")
            JSONField("field064", "value64")
        }
        #expect((doc.objectValue?.members.count) == (64))
        let plan = try JSONSchemaCompiler().compile(schema)
        #expect(try JSONSchemaValidator().validate(doc, against: plan).isValid)
        #expect(
            try !JSONSchemaValidator().validate(JSONParser().parse(#"{"field001":1}"#), against: plan).isValid
        )
    }
}
