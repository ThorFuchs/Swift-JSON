// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCBOR
import JSONFilterRuntime

/// Converts one document between JSON and CBOR.
package enum CLICBORCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        guard let form = arguments.positionals.first, ["encode", "decode"].contains(form), arguments.positionals.count <= 2 else { throw CLIError(.usage, "cborArity") }
        let command = CLICommandTable.command("cbor")
        for name in arguments.options.keys {
            if let forms = command?.option(name)?.forms, !forms.contains(form) { throw CLIError(.usage, "invalidCBOROption") }
        }
        let notation = arguments.options["notation"] != nil
        // The notation shows every item as it is, in one fixed layout.
        guard !notation || !["substitute", "compact", "indent", "tab", "sort-keys"].contains(where: { arguments.options[$0] != nil }) else { throw CLIError(.usage, "invalidCBOROption") }
        let path = arguments.positionals.count == 2 ? arguments.positionals[1] : "-"
        let inputs = [path] + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        let deterministic = arguments.options["deterministic"] != nil
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let input = try CLIInput(path: path, host: host)
        if form == "encode" {
            let policies: [String: CBORFromJSONOptions.NumberPolicy] = ["exact": .exact, "refusing": .refusing, "rounded": .rounded]
            guard let numbers = policies[arguments.options["numbers"] ?? "exact"] else { throw CLIError(.usage, "invalidNumberPolicy") }
            let document = try input.document(context: &context)
            try context.domain(.cbor); try context.meter.resetValueBounds()
            let item = try CBOR.item(document, numbers: numbers, meter: &context.meter)
            let bytes = try CBORWriter.bytes(item, deterministic: deterministic, meter: &context.meter)
            try write(bytes, to: output, context: &context)
        } else {
            let bytes = try input.contents(context: &context)
            try context.domain(.cbor)
            let item = try CBORParser.parse(bytes, deterministic: deterministic, meter: &context.meter)
            try context.meter.release(UInt64(bytes.count))
            try context.charge(.totalRecords)
            if notation {
                let text = Array(item.description.utf8) + [10]
                try context.meter.charge(.outputBytes, UInt64(text.count)); try context.meter.retain(UInt64(text.count))
                try write(text, to: output, context: &context)
            } else {
                try context.meter.resetValueBounds()
                let options: CBORToJSONOptions = arguments.options["substitute"] == nil ? .strict : .substituting
                let document = try CBORToJSON(options: options).convert(item, meter: &context.meter)
                try CLIEngine.emit(document, arguments: arguments, output: output, context: &context)
            }
        }
        try output.finish(inputs: inputs, context: &context)
        return 0
    }
    private static func write(_ bytes: [UInt8], to output: CLIOutput, context: inout CLIJobContext) throws {
        try context.charge(.totalResults); try output.write(bytes, context: &context); output.resultAccepted(context: &context)
    }
}
