// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFilterRuntime

package struct CLIArguments: Sendable {
    package let command: String
    package var positionals: [String] = []
    package var options: [String: String] = [:]
    package var repeated: [(String, String)] = []
    package var hasHelp = false
    package var capturedArguments: [String]?
    package var captureJSONArguments = false
    package init(_ argv: [String], admitted: Bool = false, context: inout CLIJobContext) throws {
        var bytes: UInt64 = 0
        for argument in argv {
            let (next, overflow) = bytes.addingReportingOverflow(UInt64(argument.utf8.count) + 1)
            guard !overflow else { throw CLIError(.resource, "counterOverflow", metric: "argvBytes") }
            bytes = next
        }
        if !admitted { try context.charge(.argvBytes, bytes); try context.work(bytes); try context.charge(.retainedBytes, bytes + UInt64(argv.count)*8) }
        guard let first = argv.first else { throw CLIError(.usage, "missingCommand") }
        if ["help", "--help", "-h", "--version"].contains(first) {
            command = first; positionals = Array(argv.dropFirst()); return
        }
        guard let entry = CLICommandTable.command(first) else { throw CLIError(.usage, "unknownCommand") }
        command = first
        var i = 1, terminated = false
        func install(_ name: String, _ value: String) throws {
            if name == "help" { hasHelp = true; return }
            guard options[name] == nil else { throw CLIError(.usage, "duplicateOption") }
            options[name] = value
        }
        while i < argv.count {
            try context.work(); let argument = argv[i]; i += 1
            if terminated || argument == "-" || !argument.hasPrefix("-") { positionals.append(argument); continue }
            if argument == "--" { terminated = true; continue }
            if argument.hasPrefix("--") {
                let pair = argument.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let inline = pair.count == 2 ? String(pair[1]) : nil
                guard let option = entry.option(String(pair[0])) else { throw CLIError(.usage, "unknownOption") }
                let name = option.name
                if option.takes == .nothing || option.takes == .remainingArguments {
                    guard inline == nil else { throw CLIError(.usage, "booleanValue") }
                    try install(name, "true")
                    if option.takes == .remainingArguments {
                        capturedArguments = Array(argv[i...]); captureJSONArguments = name == "jsonargs"; i = argv.count
                    }
                    continue
                }
                let value: String
                if let inline { value = inline }
                else { guard i < argv.count else { throw CLIError(.usage, "missingOptionValue") }; value = argv[i]; i += 1 }
                if case .binding = option.takes {
                    guard i < argv.count else { throw CLIError(.usage, "missingBindingValue") }
                    repeated.append((name, value)); repeated.append(("bindingValue", argv[i])); i += 1
                } else if option.repeats { repeated.append((name, value)) }
                else { try install(name, value) }
            } else {
                for short in argument.dropFirst() {
                    guard let option = entry.option(short: short) else { throw CLIError(.usage, "unknownOption") }
                    let name = option.name
                    if case .value = option.takes {
                        guard argument == "-f", i < argv.count else { throw CLIError(.usage, "shortValueMustBeSeparate") }
                        try install(name, argv[i]); i += 1
                    } else { try install(name, "true") }
                }
            }
        }
        for option in CLICommandTable.commonOptions + entry.options {
            if case .value(let kind) = option.takes, let value = options[option.name], !kind.accepts(value) {
                throw CLIError(.usage, option.invalidValue)
            }
        }
        if options["compact"] != nil && (options["indent"] != nil || options["tab"] != nil) || options["indent"] != nil && options["tab"] != nil { throw CLIError(.usage, "conflictingIndentation") }
        if options["merge"] != nil && options["match-key"] != nil { throw CLIError(.usage, "conflictingDiffOptions") }
        if command == "render" {
            if options["html"] != nil && (options["format"] != nil || options["output"] != nil) { throw CLIError(.usage, "conflictingHTMLOutput") }
            let format = options["format"] ?? "html"
            let htmlOnly = ["presentation", "theme", "title", "layout", "string-preview", "full-values", "inline-formatting", "value-previews"]
            if format != "html" && htmlOnly.contains(where: { options[$0] != nil }) { throw CLIError(.usage, "htmlOnlyOption") }
            if options["string-preview"] != nil && options["full-values"] != nil { throw CLIError(.usage, "conflictingValueProfile") }
            if let v = options["string-preview"] {
                guard !v.isEmpty, v.utf8.allSatisfy({ (48...57).contains($0) }), let n = UInt64(v), n < UInt64(Int.max), !n.multipliedReportingOverflow(by: 4).overflow else { throw CLIError(.usage, "invalidStringPreview") }
            }
        }
        if command == "query" {
            if options["null-input"] != nil && options["slurp"] != nil { throw CLIError(.usage, "nullSlurpConflict") }
            if options["raw-input"] != nil && options["input-framing"] != nil { throw CLIError(.usage, "rawFramingConflict") }
            let raw = ["raw-output", "raw-output0", "join-output"].filter { options[$0] != nil }
            if raw.count > 1 || !raw.isEmpty && options["ascii-output"] != nil { throw CLIError(.usage, "outputModeConflict") }
            if (options["division-scale"] == nil) != (options["rounding"] == nil) { throw CLIError(.usage, "divisionPolicyPairRequired") }
        }
        if positionals.filter({ $0 == "-" }).count > 1 { throw CLIError(.usage, "repeatedStdin") }
    }
    /// Requirements on the input documents, never on schema, limits or other side files.
    package var interoperability: JSONInteroperability { options["i-json"] == nil ? .unrestricted : .iJSON }
    package var overwrite: Bool { options["overwrite"] != nil }
    package func writingOptions(limits: JSONLimits, tabs: Bool = false) -> JSONWritingOptions {
        let tab = tabs || options["tab"] != nil
        return .init(limits: limits, indentation: options["compact"] != nil ? nil : (tab ? 1 : Int(options["indent"] ?? "2")!),
                     keyOrder: options["sort-keys"] == nil ? .insertion : .scalar,
                     numberStyle: options["number-style"] == "normalized" ? .normalized : .preserved,
                     indentationUnit: tab ? .tabs : .spaces)
    }
}
