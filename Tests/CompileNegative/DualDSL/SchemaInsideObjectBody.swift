import JSON
import JSONSchemaDSL
let _ = try JSONObjectSchema { JSONStringSchema() }.document()
