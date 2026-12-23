// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONInspection
import JSONFilterRuntime

/// Reports what one document contains, as a versioned JSON object. Input, inspection
/// and output share one ledger. Every report states its coverage; none claims a schema.
package enum CLIInspectCommand {
    package static func run(_ arguments: CLIArguments, host: any CLIHost, context: inout CLIJobContext) throws -> Int32 {
        guard let mode = arguments.positionals.first, ["shape", "structure"].contains(mode) else { throw CLIError(.usage, "invalidInspectCommand") }
        guard arguments.positionals.count <= 2 else { throw CLIError(.usage, "inputArity") }
        let foreign = mode == "shape" ? ["max-depth", "max-nodes"] : ["max-rows"]
        guard !foreign.contains(where: { arguments.options[$0] != nil }) else { throw CLIError(.usage, "invalidInspectOption") }
        let maximumRows = try count("max-rows", arguments), maximumDepth = try count("max-depth", arguments), maximumNodes = try count("max-nodes", arguments)
        let path = arguments.positionals.count == 2 ? arguments.positionals[1] : "-"
        let inputs = [path] + [arguments.options["limits-file"]].compactMap { $0 }
        guard inputs.filter({ $0 == "-" }).count <= 1 else { throw CLIError(.usage, "repeatedStdin") }
        try context.domain(.pointer)
        let selection = arguments.options["at"] ?? ""
        let pointer = try JSONPointer.parse(selection, meter: &context.meter)
        let output = try CLIOutput(destination: arguments.options["output"], overwrite: arguments.overwrite, inputs: inputs, host: host, context: &context)
        let root = try CLIInput(path: path, host: host).document(context: &context)
        try context.domain(.pointer)
        let location = try pointer.typedLocation(in: root, meter: &context.meter)
        try context.domain(.core)
        let document = JSONDocument(root: root)
        let fields: [(String, JSON)]
        if mode == "shape" {
            let evidence = try JSONShapeInspector(document: document, limits: context.meter.limits)
                .inspectArray(at: location, sampling: maximumRows.map { .prefix(maximumRows: $0) } ?? .complete, meter: &context.meter)
            fields = try shape(evidence, context: &context)
        } else {
            var reducer = StructureReducer(selection: selection, maximumNodes: maximumNodes)
            let structure = try JSONTraversal(document: document, limits: context.meter.limits)
                .inspectOwned(scope: .subtree(at: location), options: .init(depthLimit: maximumDepth), reducer: &reducer, meter: &context.meter)
            fields = try self.structure(structure, context: &context)
        }
        let report = try CLIEngine.object([("version", 1), ("inspection", .string(mode)), ("at", .string(selection))] + fields, context: &context)
        try CLIEngine.emit(report, arguments: arguments, output: output, context: &context)
        try output.finish(inputs: inputs, context: &context)
        return 0
    }

    private static func count(_ name: String, _ arguments: CLIArguments) throws -> Int? {
        guard let text = arguments.options[name] else { return nil }
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(text) else { throw CLIError(.usage, "invalidInspectCount") }
        return value
    }
    private static func number(_ value: some BinaryInteger) -> JSON { .number(JSONNumber(integer: UInt64(value))) }
    private static func kinds(_ count: (JSONTraversalKind) -> UInt64, context: inout CLIJobContext) throws -> JSON {
        try CLIEngine.object(JSONTraversalKind.allCases.map { ($0.name, number(count($0))) }, context: &context)
    }

    private static func shape(_ evidence: JSONShapeArrayEvidence, context: inout CLIJobContext) throws -> [(String, JSON)] {
        let coverage = try CLIEngine.object([("complete", .boolean(evidence.rowCoverage == .complete)), ("examinedRows", number(evidence.examinedRows)),
                                             ("totalRows", number(evidence.totalRows))], context: &context)
        let lengths = try evidence.observedArrayLengthRange.map {
            try CLIEngine.object([("minimum", number($0.lowerBound)), ("maximum", number($0.upperBound))], context: &context)
        }
        var columns: [JSON] = []
        for column in evidence.firstSeenColumns {
            try context.meter.retain(JSONLogicalWeights.arraySlot)
            columns.append(try CLIEngine.object([
                ("name", .string(column.key.string)), ("firstRow", number(column.firstRow)), ("present", number(column.present)),
                ("missing", number(column.missing)), ("null", number(column.explicitNull)),
                ("kinds", try kinds({ column.kinds[$0] }, context: &context))], context: &context))
        }
        return [("coverage", coverage), ("rowKinds", try kinds({ evidence.rowKinds[$0] }, context: &context)),
                ("arrayLengths", lengths ?? .null), ("columns", .array(columns))]
    }

    private static func structure(_ structure: StructureReducer.Result, context: inout CLIJobContext) throws -> [(String, JSON)] {
        let coverage = try CLIEngine.object([
            ("complete", .boolean(structure.summary.completion == .complete)), ("examinedNodes", number(structure.nodes.count)),
            ("unexpandedNodes", number(structure.summary.depthLimitedSubtrees)),
            ("stoppedAtMaximum", .boolean(structure.summary.completion == .visitorStopped))], context: &context)
        var counts: [JSONTraversalKind: UInt64] = [:], maximumDepth = 0, nodes: [JSON] = []
        for node in structure.nodes {
            counts[node.kind, default: 0] += 1; maximumDepth = max(maximumDepth, node.depth)
            try context.meter.retain(JSONLogicalWeights.arraySlot)
            nodes.append(try CLIEngine.object([("path", .string(node.path)), ("kind", .string(node.kind.name)), ("depth", number(node.depth)),
                                               ("children", number(node.children))], context: &context))
        }
        return [("coverage", coverage), ("kinds", try kinds({ counts[$0] ?? 0 }, context: &context)),
                ("maximumDepth", number(maximumDepth)), ("nodes", .array(nodes))]
    }
}

extension JSONTraversalKind {
    /// The kind's name in reports, which does not follow a renamed case.
    fileprivate var name: String {
        switch self {
        case .object: "object"; case .array: "array"; case .string: "string"
        case .number: "number"; case .boolean: "boolean"; case .null: "null"
        }
    }
}

/// Collects one entry per node in document order. Entries own their Pointer text.
private struct StructureReducer: JSONTraversalOwnedReducer {
    struct Node { let path: String, kind: JSONTraversalKind, depth: Int, children: Int }
    struct Result { let nodes: [Node], summary: JSONTraversalSummary }
    let selection: String
    let maximumNodes: Int?
    var nodes: [Node] = []
    /// Pointer text of the current node and its ancestors, by depth.
    var paths: [String] = []

    /// Escapes by scalar: a combining mark after `/` must not hide it.
    private static func escaped(_ key: String) -> String {
        var result = ""
        for scalar in key.unicodeScalars {
            switch scalar { case "~": result += "~0"; case "/": result += "~1"; default: result.unicodeScalars.append(scalar) }
        }
        return result
    }
    mutating func observe(_ hit: JSONTraversalHit, value: JSON, context: inout JSONTraversalContext) throws -> JSONTraversalAction {
        if let maximumNodes, nodes.count >= maximumNodes { return .stop }
        paths.removeLast(paths.count - hit.relativeDepth)
        let path: String
        if hit.relativeDepth == 0 { path = selection } else {
            let token = switch hit.absoluteLocation[hit.absoluteLocation.count - 1] {
            case .index(let index): String(index)
            case .key(let key): Self.escaped(key.string)
            }
            path = paths[hit.relativeDepth - 1] + "/" + token
        }
        // One node record plus its Pointer text, which `paths` only borrows.
        try context.work(UInt64(path.utf8.count) + 1); try context.retain(64 + UInt64(path.utf8.count))
        paths.append(path)
        let children = switch value { case .object(let object): object.count; case .array(let array): array.count; default: 0 }
        nodes.append(.init(path: path, kind: hit.kind, depth: hit.relativeDepth, children: children))
        return .continue
    }
    mutating func finish(_ summary: JSONTraversalSummary, context: inout JSONTraversalContext) throws -> Result {
        let result = Result(nodes: nodes, summary: summary); nodes = []; paths = []
        return result
    }
}
