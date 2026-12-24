// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONCLIEngine
import JSONFilterRuntime

private func parsed(_ argv: [String]) throws -> CLIArguments {
    var context = try CLIJobContext()
    return try CLIArguments(argv, context: &context)
}
private func run(_ argv: [String]) -> (status: Int32, output: String) {
    let host = CLIMemoryHost(standardInput: nil)
    let status = CLIEngine.run(host: host) { _ in (argv, admitted: false) }
    return (status, String(decoding: host.standardOutput, as: UTF8.self))
}
/// `--name` spellings in a text, without the dashes.
private func optionNames(in text: String) -> Set<String> {
    Set(text.matches(of: /--([a-z][a-z0-9-]*)/).map { String($0.output.1) })
}

@Test func commandTableNamesAreUnique() {
    #expect(Set(CLICommandTable.commands.map(\.name)).count == CLICommandTable.commands.count)
    #expect(Set(CLICommandTable.features).count == CLICommandTable.features.count)
    for command in CLICommandTable.commands {
        let options = command.options + CLICommandTable.commonOptions
        let names = options.map(\.name) + options.compactMap(\.alias), shorts = options.compactMap(\.short)
        #expect(Set(names).count == names.count && Set(shorts).count == shorts.count, "\(command.name)")
        let words = Set(command.forms.compactMap(\.words.first))
        #expect(options.allSatisfy { Set($0.forms ?? []).isSubset(of: words) }, "\(command.name)")
    }
}

@Test func commandHelpNamesExactlyTheOptionsOfTheTable() throws {
    for command in CLICommandTable.commands {
        let written = optionNames(in: try CLIHelp.text(for: command.name))
        // `query` documents jq's spelling --compact-output.
        let named = Set(written.map { command.option($0)?.name ?? $0 })
        let own = Set(command.options.map(\.name)), common = Set(CLICommandTable.commonOptions.map(\.name)).subtracting(["help"])
        #expect(own.union(common).subtracting(named).isEmpty, "\(command.name) help leaves out \(own.union(common).subtracting(named))")
        let known = own.union(common).union(["help", "jsonc"])
        #expect(named.subtracting(known).isEmpty, "\(command.name) help invents \(named.subtracting(known))")
    }
    let list = try CLIHelp.text(for: nil)
    #expect(CLICommandTable.commands.allSatisfy { list.contains("\n" + $0.name) && list.contains($0.summary) })
}

@Test func parserAcceptsEveryListedValueAndRefusesOthers() throws {
    for command in CLICommandTable.commands {
        for option in command.options + CLICommandTable.commonOptions {
            guard case .value(let kind) = option.takes, let words = kind.words else { continue }
            // A rounding rule is only accepted together with its scale.
            let companion = option.name == "rounding" ? ["--division-scale", "2"] : []
            for word in words {
                #expect(try parsed([command.name, "--" + option.name, word] + companion).options[option.name] == word)
            }
            if let standard = option.standard { #expect(words.contains(standard), "\(option.name)") }
            #expect(throws: CLIError(.usage, option.invalidValue)) { _ = try parsed([command.name, "--\(option.name)=no-such-value"]) }
        }
    }
    // Accepted since 1.4, beyond the words the completions offer.
    #expect(try parsed(["format", "--indent", "02"]).options["indent"] == "02")
    #expect(try parsed(["format", "-cS"]).options.keys.sorted() == ["compact", "sort-keys"])
    #expect(try parsed(["format", "--compact-output"]).options["compact"] != nil)
}

@Test func capabilitiesDescribeTheTable() throws {
    let result = run(["capabilities", "--json"])
    #expect(result.status == 0)
    let report = try JSONParser().parse(result.output)
    #expect(try report.requiredMember("version") == 1)
    #expect(try report.requiredMember("executable").requiredMember("version") == .string(CLIReleaseVersion.value))
    let version = try JSONParser().parse(CLIHelp.versionJSON)
    #expect(try report.requiredMember("features") == version.requiredMember("features"))
    let commands = try #require(try report.requiredMember("commands").arrayValue)
    #expect(try commands.map { try $0.requiredMember("name").stringValue } == CLICommandTable.commands.map(\.name))
    let format = try #require(commands.first), options = try #require(try format.requiredMember("options").arrayValue)
    #expect(options[0] == ["name": "--compact", "short": "-c", "alias": "--compact-output", "summary": "Write one line without whitespace", "takes": "nothing"])
    #expect(options[1] == ["name": "--indent", "summary": "Indent with this many spaces", "takes": "value", "value": "integer", "minimum": 0, "maximum": 8, "default": "2"])
    #expect(try report.requiredMember("limitMetrics").requiredMember("json").arrayValue?.count == JSONResourceMetric.allCases.count)
    let text = run(["capabilities"])
    #expect(text.status == 0 && text.output.contains("i-json"))
    #expect(run(["capabilities", "input.json"]).status == 2)
}

@Test func completionScriptsCoverTheTable() throws {
    for shell in ["bash", "zsh", "fish"] {
        let result = run(["completions", shell])
        #expect(result.status == 0)
        for command in CLICommandTable.commands {
            #expect(result.output.contains(command.name), "\(shell) \(command.name)")
            for option in command.options + CLICommandTable.commonOptions {
                let spelling = shell == "fish" ? "-l " + option.name : "--" + option.name
                #expect(result.output.contains(spelling), "\(shell) \(command.name) \(option.name)")
            }
        }
        #expect(!result.output.contains("\r") && result.output.hasSuffix("\n") && result.output.unicodeScalars.allSatisfy(\.isASCII))
    }
    #expect(run(["completions"]).status == 2)
    #expect(run(["completions", "tcsh"]).status == 2)
}
