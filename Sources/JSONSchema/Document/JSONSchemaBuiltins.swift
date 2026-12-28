// SPDX-License-Identifier: Apache-2.0
import JSON
extension JSONSchemaRegistry {
    /// Loads the official Draft 2020-12 meta-schema registry compiled into the library.
    ///
    /// - Returns: Explicit immutable official resources with retained provenance.
    /// - Throws: Parsing, resource or configuration errors, or cancellation.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public static func draft2020_12(limits: JSONLimits = .balanced) throws -> Self {
        var meter = try JSONWorkMeter(limits: limits, domain: .schemaCompilation)
        return try Self(admitted: loadBuiltins(meter: &meter))
    }
    package static func loadBuiltins(meter: inout JSONWorkMeter) throws -> [JSONSchemaDocument] {
        // The meta-schemas are compiled into the library (ADR 0025): no bundle lookup,
        // file reads or per-call hashing. BuiltinMetaSchemaTests checks the bytes
        // against Resources/Draft2020-12 and its SHA-256 pins.
        let files = builtinMetaSchemas
        _ = try meter.adding(.schemaDocuments, meter.used(.schemaDocuments), UInt64(files.count))
        var documents: [JSONSchemaDocument] = []
        documents.reserveCapacity(files.count)
        for file in files {
            let size = file.bytes
            try meter.checkpoint(); try meter.charge(.schemaDocuments); try meter.resetValueBounds()
            try meter.require(.inputBytes, size); try meter.charge(.schemaBytes, size); try meter.retain(size)
            // Copying the UTF-8 view is linear work over owned bytes, charged in one step.
            try meter.retain(size); try meter.work(size)
            let bytes = Array(file.text.utf8)
            guard UInt64(bytes.count) == size else { throw JSONSchemaCompilationFailure(.metaSchema) }
            let raw = try JSONParser().parse(bytes, meter: &meter)
            switch raw { case .object, .boolean: break; default: throw JSONSchemaCompilationFailure(.metaSchema) }
            let uri = try JSONSchemaURI.parse(file.identifier, relativeTo: nil, meter: &meter)
            try meter.retain(JSONLogicalWeights.frame)
            documents.append(JSONSchemaDocument(admitted: raw, retrievalURI: uri))
            try meter.release(size * 2)
        }
        return documents
    }
}
