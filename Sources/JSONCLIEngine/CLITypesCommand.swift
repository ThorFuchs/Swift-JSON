// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCodeGen
import JSONFilterRuntime
import JSONSchema

/// Writes Swift source for a schema, or for the schema inferred from data.
package enum CLITypesCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        let fromSchema = arguments.options["from-schema"] != nil
        // These describe data; a schema already says what they would find.
        guard !fromSchema || !["framing", "enum-limit", "formats"].contains(where: { arguments.options[$0] != nil }) else { throw CLIError(.usage, "invalidTypesOption") }
        guard !fromSchema || arguments.positionals.count <= 1 else { throw CLIError(.usage, "inputArity") }
        var options = JSONSwiftOptions(rootName: arguments.options["root-name"] ?? "Root", limits: context.meter.limits)
        guard options.hasValidRootName else { throw CLIError(.usage, "invalidRootName") }
        options.access = arguments.options["public"] == nil ? .internal : .public
        guard let numbers = JSONSwiftOptions.NumberType(rawValue: arguments.options["numbers"] ?? "decimal") else { throw CLIError(.usage, "invalidNumberType") }
        options.numbers = numbers
        let files = arguments.positionals.isEmpty ? ["-"] : arguments.positionals
        let inputs = files + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        var inference = JSONSchemaInferenceOptions(limits: context.meter.limits)
        inference.detectsFormats = arguments.options["formats"] != nil
        inference.enumLimit = try CLISchemaCommand.count("enum-limit", arguments)
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let schema = fromSchema ? try CLIInput(path: files[0], host: host).document(context: &context)
            : try CLISchemaCommand.inferredSchema(of: files, options: inference, arguments: arguments, host: host, context: &context).raw
        try context.domain(.schemaCompilation); try context.meter.resetValueBounds()
        let source = try JSONSwiftGenerator(options: options).source(for: schema, meter: &context.meter)
        try context.charge(.totalResults); try output.write(Array(source.utf8), context: &context); output.resultAccepted(context: &context)
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
}
