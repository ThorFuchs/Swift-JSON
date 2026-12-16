import JSON
import JSONSchemaDSL
import JSONValueDSL
let _ = try JSONObjectSchema { JSONField("invalid", "value") }.document()
