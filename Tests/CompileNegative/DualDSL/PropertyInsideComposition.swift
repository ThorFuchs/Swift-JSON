import JSON
import JSONSchemaDSL
let _ = try JSONAnyOf { JSONProperty("id") { JSONStringSchema() } }.document()
