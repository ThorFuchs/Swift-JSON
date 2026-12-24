// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFilterRuntime

/// What this build can do, written from ``CLICommandTable``. Version 1 only gains
/// members; renaming or removing one needs a new version.
package enum CLICapabilities {
    package static var text: String {
        """
        swift-json \(CLIReleaseVersion.value) (\(CLIHelp.platform) \(CLIHelp.architecture))
        Commands: \(CLICommandTable.commands.map(\.name).joined(separator: ", "))
        Features: \(CLICommandTable.features.joined(separator: ", "))
        Use capabilities --json for every option, value and exit status.

        """
    }

    package static var json: JSON {
        ["version": 1,
         "executable": ["name": "swift-json", "version": .string(CLIReleaseVersion.value), "revision": .string(CLIBuildIdentity.revision),
                        "revisionKind": .string(CLIBuildIdentity.kind), "platform": .string(CLIHelp.platform),
                        "architecture": .string(CLIHelp.architecture), "dialect": .string(CLIHelp.dialect)],
         "features": strings(CLICommandTable.features),
         "commands": .array(CLICommandTable.commands.map(command)),
         "commonOptions": .array(CLICommandTable.commonOptions.map(option)),
         "exitStatuses": .array(CLICommandTable.exitStatuses.map { ["status": .number(JSONNumber(integer: $0.status)), "meaning": .string($0.meaning)] }),
         "limitMetrics": ["cli": strings(CLIResourceMetric.allCases.map(\.rawValue)), "json": strings(JSONResourceMetric.allCases.map(\.rawValue))]]
    }

    private static func strings(_ values: [String]) -> JSON { .array(values.map { .string($0) }) }

    private static func command(_ command: CLICommand) -> JSON {
        ["name": .string(command.name), "summary": .string(command.summary),
         "forms": .array(command.forms.map { form in
             ["words": strings(form.words), "operands": .array(form.operands.map { operand in
                 object([("name", .string(operand.name)), ("required", .boolean(operand.required)), ("repeats", .boolean(operand.repeats))] + value(operand.kind))
             })]
         }),
         "options": .array(command.options.map(option))]
    }

    private static func option(_ option: CLIOption) -> JSON {
        var members: [(String, JSON)] = [("name", .string("--" + option.name))]
        if let short = option.short { members.append(("short", .string("-" + String(short)))) }
        if let alias = option.alias { members.append(("alias", .string("--" + alias))) }
        members.append(("summary", .string(option.summary)))
        switch option.takes {
        case .nothing: members.append(("takes", "nothing"))
        case .value(let kind): members += [("takes", "value")] + value(kind)
        case .binding(let kind): members += [("takes", "nameAndValue")] + value(kind)
        case .remainingArguments: members.append(("takes", "remainingArguments"))
        }
        if let standard = option.standard { members.append(("default", .string(standard))) }
        if option.repeats { members.append(("repeats", true)) }
        // The first word of each form that accepts the option.
        if let forms = option.forms { members.append(("forms", strings(forms))) }
        return object(members)
    }

    private static func value(_ kind: CLIValueKind) -> [(String, JSON)] {
        switch kind {
        case .choice(let words): [("value", "choice"), ("choices", strings(words))]
        case .integer(let range): [("value", "integer"), ("minimum", .number(JSONNumber(integer: range.lowerBound))), ("maximum", .number(JSONNumber(integer: range.upperBound)))]
        case .count: [("value", "integer"), ("minimum", 0)]
        case .path: [("value", "path")]
        case .text(let name): [("value", "text"), ("placeholder", .string(name))]
        case .resource: [("value", "uriAndPath"), ("placeholder", "URI=PATH")]
        }
    }

    private static func object(_ members: [(String, JSON)]) -> JSON {
        .object(JSONObject(literalMembers: members))
    }
}
