import JSON
import JSONSchemaDSL
import JSONValueDSL
let _ = try JSON.makeObject { JSONField.object("nested") { JSONElement("not-an-object-field") } }
