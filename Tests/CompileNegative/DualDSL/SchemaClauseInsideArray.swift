import JSON
import JSONSchemaDSL
import JSONValueDSL
let _ = try JSON.makeArray { Schema.type(.string) }
