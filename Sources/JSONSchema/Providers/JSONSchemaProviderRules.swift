// SPDX-License-Identifier: Apache-2.0
import JSON

/// What a profile's documentation says about each keyword. A keyword in none of the sets
/// is reported as unverified, or as unsupported where the documentation refuses all others.
private struct JSONSchemaProviderRules {
    typealias Keyword = JSONSchemaPlan.Keyword
    var supported: Set<Keyword>
    /// Accepted by the service without an effect on what the model writes.
    var unenforced: Set<Keyword> = []
    var unsupported: Set<Keyword> = []
    /// Whether names outside JSON Schema are refused, not merely undocumented.
    var refusesForeignKeywords = false
    var formats: Set<String> = []

    /// https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules, read 2026-12-26.
    /// The rules for models after Claude 5.5; output formats and strict tools share them.
    static let anthropic = Self(
        supported: [.type, .properties, .required, .additionalProperties, .items, .minItems, .enum, .const, .anyOf, .allOf,
                    .ref, .defs, .default, .title, .description, .format, .pattern],
        unenforced: [.minLength, .maxLength],
        unsupported: [.oneOf, .not, .minimum, .maximum, .exclusiveMinimum, .exclusiveMaximum, .multipleOf,
                      .maxItems, .uniqueItems, .contains, .minContains, .maxContains],
        refusesForeignKeywords: true,
        formats: ["date-time", "time", "date", "duration", "email", "hostname", "uri", "ipv4", "ipv6", "uuid"])

    /// https://aistudio.google.com/docs/structured-output#json-schema-support, read 2026-12-26.
    static let gemini = Self(
        supported: [.type, .properties, .required, .additionalProperties, .items, .prefixItems, .minItems, .maxItems, .enum,
                    .minimum, .maximum, .anyOf, .ref, .defs, .title, .description, .format],
        unenforced: [.allOf, .oneOf, .minLength, .maxLength, .minProperties, .maxProperties, .uniqueItems, .contains, .minContains, .maxContains],
        formats: ["date-time", "date", "time"])
}

extension JSONSchemaProviderInspection {
    private typealias Keyword = JSONSchemaPlan.Keyword

    /// Checks every schema of the root document for the profiles that share this rule table.
    mutating func inspectRules(_ compiled: CompiledJSONSchema, meter: inout JSONWorkMeter) throws -> JSONSchemaProviderCompatibility {
        let plan = compiled.plan, document = plan.nodes[plan.root].document
        try meter.retain(UInt64(plan.nodes.count) * 8)
        // `additionalProperties: false` is a declaration of the object, not a Boolean schema to report.
        var closures = Array(repeating: false, count: plan.nodes.count)
        for node in plan.nodes {
            try meter.work()
            for child in node.children { try meter.work(); if child.keyword == .additionalProperties { closures[child.target] = true } }
        }
        if profile.requiresObjectRoot { try inspectObjectRoot(plan.nodes[plan.root].raw, meter: &meter) }
        for (index, node) in plan.nodes.enumerated() where node.document == document {
            try meter.checkpoint(); try charge(.schemaNodes, 1, meter: &meter)
            let path = try typedPath(node.pointer, raw: compiled.document.raw, meter: &meter)
            guard let object = node.raw.objectValue else {
                if profile != .mcpToolV1, !closures[index] { try issue(.booleanSchema, path, meter: &meter) }
                continue
            }
            for reference in node.references where plan.nodes[reference.target].document != document {
                try charge(.referenceEdges, 1, meter: &meter)
                try issue(.externalReference, path + [.key(JSONKey(reference.keyword.rawValue))], meter: &meter)
            }
            switch profile {
            case .anthropicMessagesFormatV1, .anthropicMessagesToolV1: try inspectAnthropic(object, path, meter: &meter)
            case .geminiInteractionsFormatV1: try inspectGemini(object, path, meter: &meter)
            default: try inspectMCP(object, path, meter: &meter)
            }
        }
        try inspectCycles(compiled, meter: &meter)
        return result()
    }

    private mutating func inspectObjectRoot(_ raw: JSON, meter: inout JSONWorkMeter) throws {
        guard let object = raw.objectValue, try object.lookup("type", meter: &meter) == .string("object") else {
            try issue(.objectRootRequired, [], meter: &meter); return
        }
    }

    /// Reports each keyword by its set and returns the ones that need a look at their value.
    private mutating func keywords(_ object: JSONObject, _ rules: JSONSchemaProviderRules, _ path: [JSONLocationComponent],
                                   meter: inout JSONWorkMeter) throws -> [Keyword: JSON] {
        var found: [Keyword: JSON] = [:]
        for member in object {
            try charge(.declarations, 1, meter: &meter); try meter.retain(JSONLogicalWeights.member)
            let location = path + [.key(member.key)]
            guard let keyword = try Keyword.classify(member.key, meter: &meter) else {
                if rules.refusesForeignKeywords { try issue(.unsupportedKeyword, location, meter: &meter) }
                else { try issue(.unverifiedDeclaration, location, unverified: true, meter: &meter) }
                continue
            }
            found[keyword] = member.value
            if rules.unenforced.contains(keyword) { try issue(.unenforcedKeyword, location, meter: &meter) }
            else if rules.unsupported.contains(keyword) { try issue(.unsupportedKeyword, location, meter: &meter) }
            else if !rules.supported.contains(keyword) { try issue(.unverifiedDeclaration, location, unverified: true, meter: &meter) }
            if keyword == .title || keyword == .description, let text = member.value.stringValue { try metadataText(text, meter: &meter) }
        }
        return found
    }
    private func types(_ value: JSON?, meter: inout JSONWorkMeter) throws -> [String] {
        if let name = value?.stringValue { return [name] }
        var names: [String] = []
        for item in value?.arrayValue ?? [] { try meter.work(); try meter.retain(16); if let name = item.stringValue { names.append(name) } }
        return names
    }

    private mutating func inspectAnthropic(_ object: JSONObject, _ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws {
        let found = try keywords(object, .anthropic, path, meter: &meter)
        func at(_ keyword: Keyword) -> [JSONLocationComponent] { path + [.key(JSONKey(keyword.rawValue))] }
        let types = try types(found[.type], meter: &meter)
        if found[.type] == nil, found[.enum] == nil, found[.const] == nil, found[.anyOf] == nil, found[.allOf] == nil, found[.ref] == nil {
            try issue(.unverifiedDeclaration, path, unverified: true, meter: &meter)
        }
        if types.contains("object") || found[.properties] != nil || found[.additionalProperties] != nil,
           found[.additionalProperties] != .boolean(false) {
            try issue(.closedObjectRequired, at(.additionalProperties), meter: &meter)
        }
        for (index, value) in (found[.enum]?.arrayValue ?? []).enumerated() {
            try meter.work()
            if value.objectValue != nil || value.arrayValue != nil { try issue(.unsupportedKeyword, at(.enum) + [.index(index)], meter: &meter) }
        }
        if let value = found[.const], value.objectValue != nil || value.arrayValue != nil { try issue(.unsupportedKeyword, at(.const), meter: &meter) }
        if let count = found[.minItems], count != 0, count != 1 { try issue(.unsupportedKeyword, at(.minItems), meter: &meter) }
        if let format = found[.format]?.stringValue, !JSONSchemaProviderRules.anthropic.formats.contains(format) {
            try issue(.unsupportedFormat, at(.format), meter: &meter)
        }
        if let pattern = found[.pattern]?.stringValue { try inspectPattern(pattern, at(.pattern), meter: &meter) }
        if found[.anyOf] != nil {
            for keyword in found.keys where ![.anyOf, .title, .description].contains(keyword) {
                try meter.work()
                // Annotations are fine. For definitions beside a union the documentation is silent.
                if keyword == .defs || keyword == .default { try issue(.unverifiedDeclaration, at(.anyOf), unverified: true, meter: &meter) }
                else { try issue(.unsupportedCombination, at(.anyOf), meter: &meter) }
                break
            }
        }
        if let branches = found[.allOf]?.arrayValue, branches.count > 1 {
            var shared: Set<String>?
            for (index, branch) in branches.enumerated() {
                try meter.work()
                guard let branch = branch.objectValue else { continue }
                for keyword in ["$ref", "anyOf", "allOf"] where try branch.lookup(keyword, meter: &meter) != nil {
                    try issue(.unsupportedCombination, at(.allOf) + [.index(index)], meter: &meter); break
                }
                guard let type = try branch.lookup("type", meter: &meter) else { continue }
                let names = Set(try self.types(type, meter: &meter))
                shared = shared.map { $0.intersection(names) } ?? names
            }
            // Other conflicts between branches stay undetected.
            if shared?.isEmpty == true { try issue(.unsupportedCombination, at(.allOf), meter: &meter) }
        }
    }

    private mutating func inspectGemini(_ object: JSONObject, _ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws {
        let found = try keywords(object, .gemini, path, meter: &meter)
        func at(_ keyword: Keyword) -> [JSONLocationComponent] { path + [.key(JSONKey(keyword.rawValue))] }
        let types = try types(found[.type], meter: &meter)
        if found[.type] == nil, found[.anyOf] == nil, found[.oneOf] == nil, found[.ref] == nil {
            try issue(.unverifiedDeclaration, path, unverified: true, meter: &meter)
        }
        // Documented is one type, or one type and null.
        if types.count > 2 || types.count == 2 && !types.contains("null") { try issue(.unverifiedDeclaration, at(.type), unverified: true, meter: &meter) }
        if found[.type] != nil, found[.anyOf] != nil { try issue(.unenforcedKeyword, at(.anyOf), meter: &meter) }
        for (index, value) in (found[.enum]?.arrayValue ?? []).enumerated() {
            try meter.work()
            if value.stringValue == nil, value.numberValue == nil { try issue(.unverifiedDeclaration, at(.enum) + [.index(index)], unverified: true, meter: &meter) }
        }
        if let format = found[.format]?.stringValue, !JSONSchemaProviderRules.gemini.formats.contains(format) {
            try issue(.unsupportedFormat, at(.format), unverified: true, meter: &meter)
        }
        // The API reference allows only names with `$` beside a reference.
        if found[.ref] != nil, found.keys.contains(where: { !$0.rawValue.hasPrefix("$") }) {
            try issue(.unsupportedCombination, at(.ref), meter: &meter)
        }
    }

    /// https://modelcontextprotocol.io/specification/2026-07-28/server/tools: all of JSON Schema
    /// 2020-12 is allowed, so only the header extension is left to report.
    private mutating func inspectMCP(_ object: JSONObject, _ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws {
        for member in object {
            try charge(.declarations, 1, meter: &meter)
            if try JSONComparison.textEquals(member.key.string, "x-mcp-header", meter: &meter) {
                try issue(.unverifiedDeclaration, path + [.key(member.key)], unverified: true, meter: &meter)
            } else if ["title", "description"].contains(member.key.string), let text = member.value.stringValue { try metadataText(text, meter: &meter) }
        }
    }

    /// Finds the documented exclusions: backreferences, look-around and word boundaries.
    private mutating func inspectPattern(_ pattern: String, _ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws {
        var previous: [UInt8] = [], escaped = false
        for byte in pattern.utf8 {
            try meter.work()
            if escaped {
                escaped = false; previous = []
                // \1 to \9, \k, \b and \B
                if (49...57).contains(byte) || [107, 98, 66].contains(byte) { try issue(.unsupportedPattern, path, meter: &meter); return }
                continue
            }
            if byte == 92 { escaped = true; continue }
            // (?= (?! (?<= (?<! but not (?: or (?<name>
            if byte == 61 || byte == 33, previous.suffix(2) == [40, 63] || previous == [40, 63, 60] {
                try issue(.unsupportedPattern, path, meter: &meter); return
            }
            previous.append(byte); if previous.count > 3 { previous.removeFirst() }
        }
    }

    /// Depth-first search over references and subschemas; every edge is followed once.
    /// Which cycles count depends on the profile: all of them, those that no value can
    /// leave, or those that never reach a member or an element.
    private mutating func inspectCycles(_ compiled: CompiledJSONSchema, meter: inout JSONWorkMeter) throws {
        let plan = compiled.plan, document = plan.nodes[plan.root].document, profile = profile
        func follows(_ child: JSONSchemaPlan.Child, of object: JSONObject, meter: inout JSONWorkMeter) throws -> Bool {
            switch (profile, child.keyword) {
            case (.mcpToolV1, .allOf), (.mcpToolV1, .anyOf), (.mcpToolV1, .oneOf), (.mcpToolV1, .not),
                 (.mcpToolV1, .if), (.mcpToolV1, .then), (.mcpToolV1, .else): return true
            case (.mcpToolV1, _), (_, .defs), (_, .definitions): return false
            case (.geminiInteractionsFormatV1, .properties):
                for name in try object.lookup("required", meter: &meter)?.arrayValue ?? [] {
                    if let name = name.stringValue, let token = child.token, try JSONComparison.textEquals(name, token.string, meter: &meter) { return true }
                }
                return false
            case (.geminiInteractionsFormatV1, .items), (.geminiInteractionsFormatV1, .prefixItems):
                guard let count = try object.lookup("minItems", meter: &meter) else { return false }
                return count != 0
            case (.geminiInteractionsFormatV1, .allOf): return true
            case (.geminiInteractionsFormatV1, _): return false
            default: return true
            }
        }
        let code: JSONSchemaProviderIssueCode = profile == .mcpToolV1 ? .nonProductiveReference : .recursiveReference
        try meter.retain(UInt64(plan.nodes.count) * 8)
        // 0 new, 1 on the current path, 2 finished
        var state = Array(repeating: 0, count: plan.nodes.count)
        for start in plan.nodes.indices where plan.nodes[start].document == document && state[start] == 0 {
            var stack = [(node: start, leaving: false, from: start)]
            while let frame = stack.popLast() {
                try meter.work()
                if frame.leaving { state[frame.node] = 2; continue }
                if state[frame.node] == 1 {
                    try issue(code, typedPath(plan.nodes[frame.from].pointer, raw: compiled.document.raw, meter: &meter), meter: &meter)
                }
                guard state[frame.node] == 0 else { continue }
                state[frame.node] = 1
                try meter.retain(64); stack.append((frame.node, true, frame.from))
                let node = plan.nodes[frame.node]
                guard let object = node.raw.objectValue else { continue }
                var targets = node.references.map(\.target)
                for child in node.children where try follows(child, of: object, meter: &meter) { targets.append(child.target) }
                for target in targets where plan.nodes[target].document == document {
                    try charge(.referenceEdges, 1, meter: &meter)
                    try meter.retain(64); stack.append((target, false, frame.node))
                }
            }
        }
    }
}
