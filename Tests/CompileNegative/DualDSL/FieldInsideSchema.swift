import JSON
import JSONSchemaDSL
import JSONValueDSL
let _ = try JSONSchemaDSL.document { JSONField("invalid", "value") }
