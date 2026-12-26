// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema
import JSONSchemaExamples
import JSONFilterRuntime

package enum CLISchemaCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        let form = arguments.positionals.first ?? ""
        let command = CLICommandTable.command("schema")
        for name in Array(arguments.options.keys) + arguments.repeated.map(\.0) {
            if let forms = command?.option(name)?.forms, !forms.contains(form) { throw CLIError(.usage, "invalidSchemaOption") }
        }
        if form == "infer" { return try infer(arguments, host: host, context: &context) }
        if form == "example" { return try example(arguments, host: host, context: &context) }
        let provider = arguments.positionals.first == "provider"
        var purpose: JSONSchemaProviderProfile?
        let schemaPath: String
        if provider {
            guard arguments.positionals.count == 3 else { throw CLIError(.usage, "invalidSchemaCommand") }
            switch arguments.positionals[1] {
            case "openai-format": purpose = .openAIResponsesFormatV1
            case "openai-tool": purpose = .openAIResponsesFunctionV1
            case "anthropic-format": purpose = .anthropicMessagesFormatV1
            case "anthropic-tool": purpose = .anthropicMessagesToolV1
            case "gemini-format": purpose = .geminiInteractionsFormatV1
            case "mcp-tool": purpose = .mcpToolV1
            case "apple-check": throw CLIError(.usage, "capabilityUnavailable")
            default: throw CLIError(.usage, "unknownSchemaCommand")
            }
            if purpose!.isNamed {
                guard let name = arguments.options["name"], !name.isEmpty else { throw CLIError(.usage, "providerNameRequired") }
                try context.work(UInt64(name.utf8.count))
                guard purpose!.accepts(name: name) else { throw CLIError(.usage, "invalidProviderName") }
            } else if arguments.options["name"] != nil || arguments.options["description"] != nil {
                throw CLIError(.usage, "providerNameUnused")
            }
            schemaPath = arguments.positionals[2]
        } else {
            guard arguments.positionals.count == 2, arguments.positionals[0] == "check" else { throw CLIError(.usage, "invalidSchemaCommand") }
            schemaPath = arguments.positionals[1]
        }
        let inputs = try inputPaths(schemaPath, arguments, context: &context)
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let raw = try CLIInput(path: schemaPath, host: host).document(context: &context)
        let registry = try registry(arguments, host: host, context: &context)
        if let purpose {
            var limits: JSONSchemaProviderLimits = context.limits.profileName == "conservative" ? .conservative : context.limits.profileName == "offline" ? .offline : .balanced
            limits.json = context.meter.limits
            let bridge = JSONProviderSchema(profile: purpose, limits: limits)
            let value: JSON, status: Int32
            do {
                value = try bridge.prepare(raw, name: arguments.options["name"], description: arguments.options["description"], registry: registry, meter: &context.meter)
                status = 0
            } catch JSONSchemaProviderFailure.incompatible(let compatibility) {
                value = try compatibilityJSON(compatibility, context: &context); status = 1
            }
            try CLIEngine.emit(value, arguments: arguments, output: output, compact: true, context: &context)
            try output.finish(inputs: inputs, context: &context)
            return status
        }
        let plan = try JSONSchemaCompiler(options: .init(limits: context.meter.limits)).compile(raw, registry: registry, meter: &context.meter)
        var metadata: [(String, JSON)] = [("completed", .boolean(true)), ("dialect", .string("https://json-schema.org/draft/2020-12/schema")), ("schemaKind", .string(plan.document.raw.isBooleanSchema ? "boolean" : "object")), ("documents", .number(JSONNumber(integer: plan.plan.documents.count))), ("compiledNodes", .number(JSONNumber(integer: plan.plan.nodes.count))), ("resources", .number(JSONNumber(integer: plan.plan.resources.count)))]
        if let uri = plan.document.retrievalURI { metadata.append(("retrievalURI", .string(uri.string))) }
        let value = try CLIEngine.object(metadata, context: &context)
        try CLIEngine.emit(value, arguments: arguments, output: output, compact: true, context: &context)
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
    /// The schema, its resources and the limits file; at most one of them is standard input.
    private static func inputPaths(_ schemaPath: String, _ arguments: CLIArguments, context: inout CLIJobContext) throws -> [String] {
        let resourcePaths = try arguments.repeated.map { pair -> String in
            let parts = pair.1.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.0 == "resource", parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { throw CLIError(.usage, "invalidResource") }
            try context.work(UInt64(pair.1.utf8.count)); return String(parts[1])
        }
        let inputs = [schemaPath] + resourcePaths + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        return inputs
    }
    /// Reads the `--resource` documents that ``inputPaths(_:_:context:)`` has checked.
    private static func registry(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> JSONSchemaRegistry {
        try context.domain(.schemaCompilation)
        var documents: [JSONSchemaDocument] = []
        for pair in arguments.repeated {
            let parts = pair.1.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            try context.meter.resetValueBounds()
            let resource = try CLIInput(path: String(parts[1]), host: host).document(context: &context)
            try context.domain(.schemaCompilation)
            let uri = try JSONSchemaURI.parse(String(parts[0]), relativeTo: nil, meter: &context.meter)
            try context.meter.retain(32)
            documents.append(try JSONSchemaDocument(resource, retrievalURI: uri, meter: &context.meter))
        }
        return try JSONSchemaRegistry.checked(documents, meter: &context.meter)
    }

    /// Writes a value only after the validator has accepted it. Every way to end without
    /// one is a failure with its own code, see ``CLIDiagnostics``.
    private static func example(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        guard arguments.positionals.count <= 2 else { throw CLIError(.usage, "invalidSchemaCommand") }
        var seed: UInt64?
        if let text = arguments.options["seed"] {
            guard text.utf8.allSatisfy({ (48...57).contains($0) }), let value = UInt64(text) else { throw CLIError(.usage, "invalidSeed") }
            seed = value
        }
        let schemaPath = arguments.positionals.count == 2 ? arguments.positionals[1] : "-"
        let inputs = try inputPaths(schemaPath, arguments, context: &context)
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let raw = try CLIInput(path: schemaPath, host: host).document(context: &context)
        let registry = try registry(arguments, host: host, context: &context)
        let schema = JSONSchemaOptions(limits: context.meter.limits, formatAssertion: arguments.options["assert-formats"] != nil)
        var options = JSONSchemaExampleOptions(limits: context.meter.limits, compilationOptions: schema, validationOptions: schema)
        if let text = arguments.options["max-attempts"] {
            guard text.utf8.allSatisfy({ (48...57).contains($0) }), let value = UInt64(text), value > 0, value < .max else { throw CLIError(.usage, "invalidMaxAttempts") }
            options.maximumAttempts = value
        }
        try context.meter.resetValueBounds()
        let document = try JSONSchemaDocument(raw, meter: &context.meter)
        let generator = try JSONSchemaExampleGenerator(document: document, registry: registry, options: options, meter: &context.meter)
        try context.domain(.core); try context.meter.resetValueBounds()
        // Without a seed the smallest candidates in a fixed order; a seed varies the choice.
        let result = try generator.generate(seed: seed ?? 0, profile: seed == nil ? .minimal : .demonstration, meter: &context.meter)
        var value = result.value
        if arguments.options["provenance"] != nil {
            let provenance = try CLIEngine.object([
                ("generator", .string(result.generatorVersion)), ("profile", .string(seed == nil ? "minimal" : "demonstration")),
                // Text, because a seed can exceed what other JSON software reads exactly.
                ("seed", .string(String(result.seed))), ("attempts", .number(JSONNumber(integer: result.attempts))),
                ("schemaDigest", try digest(result.schemaDigestAlgorithm, result.sourceSnapshotDigest, context: &context)),
                ("corpusDigest", try digest(result.corpusDigestAlgorithm, result.corpusDigest, context: &context)),
                ("policyDigest", try digest(result.policyDigestAlgorithm, result.policyDigest, context: &context)),
                ("traceDigest", try digest(result.traceDigestAlgorithm, result.traceDigest, context: &context))], context: &context)
            value = try CLIEngine.object([
                ("value", result.value), ("valid", .boolean(result.validation.isValid)),
                ("formatsAsserted", .boolean(result.validationOptions.formatAssertion)), ("provenance", provenance)], context: &context)
        }
        try CLIEngine.emit(value, arguments: arguments, output: output, context: &context)
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
    private static func digest(_ algorithm: String, _ value: String, context: inout CLIJobContext) throws -> JSON {
        try CLIEngine.object([("algorithm", .string(algorithm)), ("value", .string(value))], context: &context)
    }

    /// Describes the records of all inputs in one schema. Records are read one at a time
    /// and released, so memory grows with the schema.
    private static func infer(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        var options = JSONSchemaInferenceOptions(limits: context.meter.limits)
        options.closesObjects = arguments.options["strict"] != nil
        options.detectsFormats = arguments.options["formats"] != nil
        options.includesBounds = arguments.options["bounds"] != nil
        options.enumLimit = try count("enum-limit", arguments)
        options.exampleLimit = try count("examples", arguments)
        options.tupleLimit = try count("tuples", arguments)
        let paths = Array(arguments.positionals.dropFirst()), files = paths.isEmpty ? ["-"] : paths
        let inputs = files + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let schema = try inferredSchema(of: files, options: options, arguments: arguments, host: host, context: &context)
        try CLIEngine.emit(schema.raw, arguments: arguments, output: output, context: &context)
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
    /// Reads every record of the files and describes them together. Shared with `types`.
    static func inferredSchema(of files: [String], options: JSONSchemaInferenceOptions, arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> JSONSchemaDocument {
        guard let framing = CLIInputFraming(rawValue: arguments.options["framing"] ?? "values"),
              [.document, .values, .ndjson].contains(framing) else { throw CLIError(.usage, "invalidInputFraming") }
        var evidence = try JSONSchemaEvidence(options: options, meter: &context.meter)
        var cursor = CLIInputCursor(files: files, framing: framing, syntax: context.syntax, host: host)
        defer { try? cursor.close(context: &context) }
        while var record = try cursor.next(context: &context) {
            try evidence.observe(record.value, meter: &context.meter)
            try record.release(context: &context)
        }
        try context.domain(.core)
        return try evidence.document(meter: &context.meter)
    }
    static func count(_ name: String, _ arguments: CLIArguments) throws -> Int {
        guard let text = arguments.options[name] else { return 0 }
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(text) else { throw CLIError(.usage, "invalidInferenceCount") }
        return value
    }
    private static func compatibilityJSON(_ report: JSONSchemaProviderCompatibility, context: inout CLIJobContext) throws -> JSON {
        var issues: [JSON] = []
        for issue in report.issues {
            try context.work(); try context.meter.retain(32)
            var path: [JSON] = []
            for component in issue.path {
                try context.work(); try context.meter.retain(32)
                switch component {
                case .key(let key): path.append(try CLIEngine.object([("kind", .string("key")), ("key", .string(key.string))], context: &context))
                case .index(let index): path.append(try CLIEngine.object([("kind", .string("index")), ("index", .number(JSONNumber(integer: index)))], context: &context))
                }
            }
            issues.append(try CLIEngine.object([("code", .string(issue.code.rawValue)), ("path", .array(path)), ("unverified", .boolean(issue.unverified)), ("explanation", .string(issue.explanation))], context: &context))
        }
        return try CLIEngine.object([("compatible", .boolean(report.isCompatible)), ("profile", .string(report.profile.rawValue)), ("revision", .string(report.profile.revision)), ("capabilityCategory", .string(report.profile.capabilityCategory)), ("issues", .array(issues)), ("truncated", .boolean(report.truncated))], context: &context)
    }

}
private extension JSON { var isBooleanSchema: Bool { if case .boolean = self { return true }; return false } }
