// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath
import JSONFilterRuntime

/// Distinct RFC 9535 host command; never aliases the Transform compiler.
package enum CLIJSONPathCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        guard (1...2).contains(arguments.positionals.count) else { throw CLIError(.usage, "jsonpathArity") }
        let query = arguments.positionals[0]
        let path = arguments.positionals.count == 2 ? arguments.positionals[1] : "-"
        let inputs = [path] + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        // Scan actual UTF-8 against the CLI query-source cap before compiling.
        for _ in query.utf8 { try context.charge(.querySourceBytes); try context.work() }
        try context.domain(.core)
        let plan = try JSONPathCompiler.compileAccounted(query, meter: &context.meter)
        try context.meter.resetValueBounds()
        let root = try CLIInput(path: path, host: host).document(context: &context)
        try context.domain(.core)
        let matches = try JSONPathEvaluator.evaluateAccounted(root, using: plan, meter: &context.meter)
        // The evaluator's full intermediate/final lists were already bounded by
        // the core ledger. Reject CLI result count before any output is accepted.
        try context.require(.totalResults, UInt64(matches.count))
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        for match in matches {
            try context.checkpoint()
            let before = context.meter.used(.retainedBytes)
            // Fixed keys; values/path alias the still-charged evaluator storage.
            let record = try CLIEngine.object([("path", .string(match.normalizedPath)), ("value", match.value)], context: &context)
            try CLIEngine.emit(record, arguments: arguments, output: output, compact: true, context: &context)
            let after = context.meter.used(.retainedBytes)
            guard after >= before else { throw CLIError(.usage, "invalidOutputOwnership") }
            try context.meter.release(after - before)
        }
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
}
