// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPatch
import JSONFilterRuntime

/// Writes the patch that turns one document into another. Both inputs, the comparison
/// and the output share one ledger. With `--check`, differing documents exit 1.
package enum CLIDiffCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        guard arguments.positionals.count == 2 else { throw CLIError(.usage, "diffArity") }
        let inputs = arguments.positionals + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let before = try CLIInput(path: arguments.positionals[0], host: host).document(context: &context)
        try context.meter.resetValueBounds()
        let after = try CLIInput(path: arguments.positionals[1], host: host).document(context: &context)
        try context.domain(.patch); try context.meter.resetValueBounds()
        let patch: JSON, isEqual: Bool
        if arguments.options["merge"] != nil {
            patch = try JSONMergePatch.difference(from: before, to: after, meter: &context.meter).patch
            // A merge patch does not tell: a target that is not an object is always its own patch.
            isEqual = try arguments.options["check"] == nil || JSONComparison.equals(before, after, meter: &context.meter)
        } else {
            let matching = arguments.options["match-key"].map { JSONArrayMatching.key($0) } ?? .position
            let difference = try JSONPatch.difference(from: before, to: after, matching: matching, meter: &context.meter)
            isEqual = difference.operations.isEmpty
            patch = try difference.json(meter: &context.meter)
        }
        try CLIEngine.emit(patch, arguments: arguments, output: output, context: &context)
        try output.finish(inputs: inputs, context: &context)
        return arguments.options["check"] != nil && !isEqual ? 1 : 0
    }
}
