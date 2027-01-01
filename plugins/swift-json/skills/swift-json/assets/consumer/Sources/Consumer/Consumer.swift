// SPDX-License-Identifier: Apache-2.0
// Canonical executable recipes. No private APIs or serialized Foundation bridge.
import Foundation
import JSON
import JSONBridges
import JSONSchema
import JSONSchemaExamples
import JSONStreaming
import JSONPatch
import JSONRendering
import JSONInspection
import JSONTransform
import JSONValueDSL
import JSONSchemaDSL
import JSONPath
import JSONFoundationModels
import JSONCommands
import JSONCodeGen

struct RecipeFailure: Error { let id: String }
func check(_ id: String, _ condition: Bool) throws {
    guard condition else { throw RecipeFailure(id: id) }
    print("KIT_CHECK \(id) passed")
}
/// Since 2.0 an operation reports its work through `statistics: &statistics`.
func measured<T>(_ body: (inout JSONOperationStatistics) throws -> T) throws -> JSONOperationReport<T> {
    try JSONOperationReport.collecting(body)
}

// RECIPE exact-presence
func exactPresence() throws {
    let root = try JSON.parse(#"{"n":9007199254740993,"note":null}"#)
    var statistics = JSONOperationStatistics()
    let n = try root.read(statistics: &statistics) { try $0["n"].requiredInteger(as: UInt64.self) }
    try check("exact-integer", n == 9_007_199_254_740_993)
    try check("read-work", statistics[.workUnits] > 0)
    let text = String(decoding: try JSONWriter().write(root), as: UTF8.self)
    try check("exact-write", text.contains("9007199254740993"))
    try check("strict-roundtrip", JSON.parse(text) == root)
    try check("null", root.presence(of: "note") == .null)
    try check("absent", root.presence(of: "missing") == .absent)
    let keys = try JSONObject(members: [JSONMember("\u{e9}", value: 1), JSONMember("e\u{301}", value: 2)])
    try check("scalar-keys", keys.count == 2 && keys["\u{e9}"] == 1 && keys["e\u{301}"] == 2)
    do {
        _ = try JSONObject(members: [JSONMember("a", value: 1), JSONMember("a", value: 2)])
        throw RecipeFailure(id: "duplicate-accepted")
    } catch let failure as JSONFailure {
        try check("duplicate-rejected", failure.code == .duplicateKey)
    }
}

// RECIPE native-numbers
func nativeNumbers() throws {
    let n: UInt64 = 9_007_199_254_740_993
    try check("integer-bridge", UInt64(jsonNumber: JSONNumber(integer: n)) == n)
    let tenth = try JSONNumber(parsing: "0.1")
    do {
        _ = try Double(jsonNumber: tenth) // Default requires mathematical equality.
        throw RecipeFailure(id: "inexact-accepted")
    } catch let failure as JSONFailure {
        try check("exact-rejected", failure.category == .conversion && failure.code == .inexactConversion)
    }
    let rounded = try Double(jsonNumber: tenth, policy: .rounded) // Explicit caller decision.
    try check("finite-rounding", rounded.isFinite && rounded == 0.1)
    try check("roundtrip-text", JSONNumber.fromFiniteDouble(rounded) == tenth)
}

// RECIPE schema
func schemaEvaluation() throws {
    let document = try JSONSchemaDocument(JSON.parse(#"{"type":"integer","minimum":0}"#))
    let plan = try JSONSchemaCompiler().compile(document, registry: .empty)
    let validator = JSONSchemaValidator(options: .init(limits: .balanced))
    let valid = try measured { try validator.validate(42, against: plan, statistics: &$0) }
    let invalid = try validator.validate(-1, against: plan)
    try check("schema-valid", valid.result.isValid && valid.result.diagnosticsComplete)
    try check("schema-invalid", !invalid.isValid && invalid.diagnosticsComplete)
    try check("schema-work", valid.statistics[.evaluationWorkUnits] > 0)
    var limits = JSONLimits.balanced
    limits[.evaluationWorkUnits] = 0
    do {
        _ = try JSONSchemaValidator(options: .init(limits: limits)).validate(42, against: plan)
        throw RecipeFailure(id: "exhaustion-accepted")
    } catch let failure as JSONFailure {
        try check("schema-operational", failure.category == .resource && failure.resource?.metric == .evaluationWorkUnits)
    }
    limits = .balanced
    limits[.issues] = 0
    let partial = try JSONSchemaValidator(options: .init(limits: limits, diagnosticPolicy: .bestEffort))
        .validate(-1, against: plan)
    try check("diagnostic-incomplete", !partial.isValid && !partial.diagnosticsComplete && partial.issues.isEmpty)
    let packaged = try JSONSchemaRegistry.draft2020_12()
    try check("packaged-registry", packaged.documents.count == 9)
}

// RECIPE examples
func certifiedExamples() throws {
    let document = try JSONSchemaDocument(JSON.parse(#"{"type":"integer","minimum":9007199254740993}"#))
    let generator = try JSONSchemaExampleGenerator(document: document)
    let first = try generator.generate(seed: 42, profile: .minimal)
    let second = try generator.generate(seed: 42, profile: .minimal)
    try check("example-certified", first.validation.isValid && first.validation.diagnosticsComplete)
    try check("example-repeatable", first.value == second.value && first.traceDigest == second.traceDigest)
    let independent = try JSONSchemaCompiler().compile(document).validate(first.value)
    try check("example-independent-verdict", independent.isValid)
    try check("example-exact", first.value.numberValue == JSONNumber(parsing: "9007199254740993"))
}

struct Chunks: AsyncSequence, Sendable {
    typealias Element = JSONByteChunk
    let bytes: [UInt8]
    struct Iterator: AsyncIteratorProtocol {
        let bytes: [UInt8]
        var offset = 0
        mutating func next() async -> JSONByteChunk? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return JSONByteChunk([bytes[offset]]) // Splits tokens and UTF-8 scalars.
        }
    }
    func makeAsyncIterator() -> Iterator { Iterator(bytes: bytes) }
}

// RECIPE streaming
func chunkedNDJSON() async throws {
    var iterator = NDJSONValueSequence(Chunks(bytes: Array("1\r\n\"é\"\nnull".utf8))).makeAsyncIterator()
    var values: [JSON] = []
    while let value = try await iterator.next() { values.append(value) }
    try check("ndjson-final-no-newline", values == [1, .string("é"), .null])
    let afterEOF = try await iterator.next()
    try check("ndjson-terminal-eof", afterEOF == nil)
    var bad = NDJSONValueSequence(Chunks(bytes: Array("1\n{\"x\":".utf8))).makeAsyncIterator()
    let first = try await bad.next()
    try check("ndjson-provisional-record", first == 1)
    do {
        _ = try await bad.next()
        throw RecipeFailure(id: "truncated-accepted")
    } catch let failure as JSONFailure {
        try check("ndjson-truncated", failure.category == .syntax && failure.code == .unexpectedEOF && failure.location?.record == 2)
    }
    let afterError = try await bad.next()
    try check("ndjson-terminal-error", afterError == nil)
    var limits = JSONLimits.balanced
    limits[.totalRecords] = 1
    var bounded = NDJSONValueSequence(Chunks(bytes: Array("1\n2".utf8)), options: .init(limits: limits)).makeAsyncIterator()
    _ = try await bounded.next()
    do {
        _ = try await bounded.next()
        throw RecipeFailure(id: "record-limit-accepted")
    } catch let failure as JSONFailure {
        try check("ndjson-cumulative-limit", failure.resource?.metric == .totalRecords)
    }
    let afterLimit = try await bounded.next()
    try check("ndjson-terminal-limit", afterLimit == nil)
}

// RECIPE navigation
func navigationCoverage() throws {
    let root = try JSON.parse(#"{"items":[1,null],"label":"x"}"#)
    let walk = JSONTraversal(document: JSONDocument(root: root))
    let physical = try walk.collect(scope: .subtree(at: [.key("items")]), maximumRecords: 3)
    try check("physical", physical.result.nodes.count == 3 && physical.result.summary.completion == .complete)
    let virtual = try walk.collect(scope: .virtual(roots: [[.key("label")], [.key("items"), .index(1)]]), maximumRecords: 2)
    try check("virtual", virtual.result.nodes.map(\.kind) == [.string, .null] && virtual.result.summary.completion == .complete)
    let restricted = try walk.collect(options: .init(depthLimit: 0), maximumRecords: 1)
    try check("coverage-restricted", restricted.result.summary.completion == .restricted)
    let stopped = try walk.visit { _, _ in .stop }
    try check("coverage-stopped", stopped.result.completion == .visitorStopped)
    var limits = JSONLimits.balanced
    limits[.workUnits] = physical.statistics[.workUnits] - 1
    do {
        _ = try JSONTraversal(document: walk.document, limits: limits).collect(scope: .subtree(at: [.key("items")]), maximumRecords: 3)
        throw RecipeFailure(id: "navigation-limit-accepted")
    } catch let failure as JSONFailure {
        try check("navigation-cumulative-limit", failure.resource?.metric == .workUnits)
    }
}

// RECIPE patch
func stagedPatch() throws {
    let original = try JSON.parse(#"{"n":1}"#)
    let success = try JSONPatch(json: JSON.parse(#"[{"op":"replace","path":"/n","value":2}]"#))
    try check("patch-success", success.applying(to: original) == .document(JSON.parse(#"{"n":2}"#)))
    let failure = try JSONPatch(json: JSON.parse(#"[{"op":"replace","path":"/n","value":2},{"op":"test","path":"/n","value":3}]"#))
    do {
        _ = try failure.applying(to: original)
        throw RecipeFailure(id: "failed-test-accepted")
    } catch let error as JSONFailure {
        try check("patch-failed-test", error.code == .failedTest)
    }
    try check("patch-caller-preserved", original == JSON.parse(#"{"n":1}"#))
    let remove = try JSONPatch(json: JSON.parse(#"[{"op":"remove","path":""}]"#)).applying(to: original)
    try check("root-removal", remove == .removed && remove != .document(.null))
    try check("merge-patch", JSONMergePatch(.null).applying(to: original) == .null)
}

// RECIPE html
func inertHTML() throws {
    let value = try JSON.buildObject { try $0.append("<img onerror=alert(1)>", value: .string("<script>alert(1)</script>")) }
    let html = try JSONHTMLRenderer().renderString(value)
    try check("html-escaped-value", html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
    try check("html-escaped-key", html.contains("&lt;img onerror=alert(1)&gt;"))
    try check("html-inert-data", !html.contains("<script>alert(1)</script>") && !html.contains("<img onerror=alert(1)>"))
}

// RECIPE located-stream
func locatedRootArray() async throws {
    let text = Array(#" [9007199254740993, {"k":"é"} ,null]"#.utf8)
    var spans: [(UInt64, JSONSourceSpan)] = []
    var completed = false
    for try await event in JSONLocatedTopLevelArraySequence(Chunks(bytes: text)) {
        switch event {
        case .element(let index, _, let span): spans.append((index, span)) // Provisional until completion.
        case .documentCompleted: completed = true
        }
    }
    let slices = spans.map { String(decoding: text[Int($0.1.start)..<Int($0.1.end)], as: UTF8.self) }
    try check("located-byte-spans", spans.map(\.0) == [0, 1, 2] && slices == ["9007199254740993", #"{"k":"é"}"#, "null"])
    try check("located-completed", completed)
    var truncated = JSONLocatedTopLevelArraySequence(Chunks(bytes: Array("[1,2".utf8))).makeAsyncIterator()
    var provisional = 0
    do {
        while let event = try await truncated.next() {
            if case .element = event { provisional += 1 }
            if case .documentCompleted = event { throw RecipeFailure(id: "truncated-array-completed") }
        }
        throw RecipeFailure(id: "truncated-array-accepted")
    } catch let failure as JSONFailure {
        try check("located-truncated", provisional == 2 && failure.code == .unexpectedEOF) // Yields did not certify.
    }
}

// RECIPE shape-snapshot
func shapeAndSnapshot() throws {
    let document = JSONDocument(root: try JSON.parse(#"[{"id":1,"note":null},{"id":2},{"id":"x","extra":true}]"#))
    let complete = try JSONShapeInspector(document: document).inspectArray()
    let id = complete.result.firstSeenColumns.first { $0.key == "id" }
    let note = complete.result.firstSeenColumns.first { $0.key == "note" }
    try check("shape-complete", complete.result.rowCoverage == .complete && complete.result.totalRows == 3)
    try check("shape-observed-kinds", id?.present == 3 && id?.kinds.numbers == 2 && id?.kinds.strings == 1)
    try check("shape-null-vs-missing", note?.explicitNull == 1 && note?.missing == 2)
    let prefix = try JSONShapeInspector(document: document).inspectArray(sampling: .prefix(maximumRows: 1))
    try check("shape-prefix-not-complete", prefix.result.rowCoverage == .prefix(examined: 1, total: 3))
    let snapshot = try JSONStructuralSnapshotBuilder(document: document).build().result
    try check("snapshot-root", snapshot.record(at: 0).kind == .array && snapshot.record(at: 0).childCount == 3)
    try check("snapshot-value", snapshot.value(for: 1).result == document.root.arrayValue?[0])
}

// RECIPE batch
func orderedBatch() throws {
    let document = JSONDocument(root: try JSON.parse(#"{"n":9007199254740993,"note":null,"list":[1]}"#))
    let batch = JSONInspectionBatch(document: document)
    let paths: [[JSONLocationComponent]] = [[.key("n")], [.key("note")], [.key("n")]]
    let values = try batch.values(at: paths)
    try check("batch-ordered-repeats", values.result == [.number(try JSONNumber(parsing: "9007199254740993")), .null, .number(try JSONNumber(parsing: "9007199254740993"))])
    try check("batch-one-ledger", values.statistics[.workUnits] > 0)
    let optional = try batch.optionalValues(at: [[.key("note")], [.key("missing")], [.key("list"), .index(5)]])
    try check("optional-null-is-value", optional.result[0] == .some(.null))
    try check("optional-missing-is-nil", optional.result[1] == .none && optional.result[2] == .none)
    do {
        _ = try batch.values(at: [[.key("missing")]])
        throw RecipeFailure(id: "batch-missing-accepted")
    } catch let failure as JSONAccessFailure {
        try check("batch-missing-throws", failure.cause.code == .missingMember)
    }
    do {
        _ = try batch.optionalValues(at: [[.key("n"), .key("x")]])
        throw RecipeFailure(id: "optional-wrong-kind-accepted")
    } catch is JSONAccessFailure {
        try check("optional-wrong-kind-throws", true)
    }
    do {
        _ = try batch.values(at: paths, maximumRequests: 2)
        throw RecipeFailure(id: "batch-capacity-accepted")
    } catch let failure as JSONInspectionBatchFailure {
        try check("batch-request-limit", failure == .requestLimitExceeded(limit: 2, actual: 3))
    }
}

// RECIPE store
func configuredStore() throws {
    let document = JSONDocument(root: try JSON.parse(#"""
        {"users":[{"id":9007199254740993,"boss":null},{"id":7.0,"boss":{"collection":"users","id":9007199254740993}}],
         "tags":[{"id":"é"},{"id":"é"}]}
        """#))
    let profile = JSONStoreProfile(version: .v1, collectionsAt: [], collections: [
        .init(name: "users", recordsAt: [.key("users")], idKey: "id", idKind: .integer,
              referenceFields: [.init(key: "boss", presence: .required, nullable: true)]),
        .init(name: "tags", recordsAt: [.key("tags")], idKey: "id", referenceFields: [])
    ], references: .strict(marker: .v1))
    let store = try JSONStoreBuilder(document: document, profile: profile).build().result
    try check("store-built", store.recordCount == 4 && store.collectionIndex(named: "tags") == 1)
    guard let seven = try store.lookup(collection: "users", id: 7).result,
          let big = try store.lookup(collection: "users", id: .integer(JSONNumber(parsing: "9007199254740993"))).result
    else { throw RecipeFailure(id: "store-lookup-missing") }
    try check("store-integer-exact", seven.row == 1 && big.row == 0)
    try check("store-no-kind-conversion", try store.lookup(collection: "users", id: "7").result == nil)
    let composed = try store.lookup(collection: "tags", id: "é").result
    let decomposed = try store.lookup(collection: "tags", id: "e\u{301}").result
    try check("store-scalar-ids", composed != nil && decomposed != nil && composed != decomposed)
    try check("store-follow-complete", try store.follow(from: seven).result == [seven, big])
    let values = try store.values(at: [big, seven, big])
    try check("store-batch", values.result.count == 3 && values.result[0] == values.result[2])
    var bounds = JSONStoreFollowLimits()
    bounds.maximumResults = 1
    do {
        _ = try store.follow(from: seven, bounds: bounds)
        throw RecipeFailure(id: "store-follow-truncated")
    } catch let failure as JSONStoreFailure {
        try check("store-follow-capacity", failure.code == .capacityExceeded && failure.capacity == .maximumResults)
    }
    let rebuilt = try JSONStoreBuilder(document: document, profile: profile).build().result
    do {
        _ = try rebuilt.value(at: seven)
        throw RecipeFailure(id: "store-foreign-position")
    } catch let failure as JSONStoreFailure {
        try check("store-owner-bound", failure.code == .invalidPosition)
    }
    let dangling = JSONDocument(root: try JSON.parse(#"{"users":[{"id":1,"boss":{"collection":"users","id":2}}],"tags":[]}"#))
    do {
        _ = try JSONStoreBuilder(document: dangling, profile: profile).build()
        throw RecipeFailure(id: "store-dangling-accepted")
    } catch let failure as JSONStoreFailure {
        try check("store-dangling-refused", failure.code == .referenceDanglingID)
    }
}

// RECIPE transform
func boundedTransform() throws {
    let program = try JSONTransformProgram.compile(".[] | .amount")
    let input = try JSON.parse(#"[{"amount":9007199254740993},{"amount":0.10000000000000001}]"#)
    let output = try program.withExecution(input: input) { execution in
        var values: [JSON] = []
        while let next = try execution.next() { values.append(next.value) } // Pull to EOF.
        return values
    }
    let text = String(decoding: try JSONWriter(options: .init(numberStyle: .preserved)).write(.array(output.result)), as: UTF8.self)
    try check("transform-exact", text == "[9007199254740993,0.10000000000000001]")
    var limits = JSONTransformLimits()
    limits[.results] = 1
    do {
        _ = try program.withExecution(input: input, limits: limits) { execution in
            while try execution.next() != nil {}
        }
        throw RecipeFailure(id: "transform-limit-accepted")
    } catch let failure as JSONTransformFailure {
        try check("transform-terminal-limit", failure.category == .resource && failure.metric == "results")
    }
    let selection = try JSONTransformProgramDefinition.prepare(
        source: ".[] | select($values[.].enabled)", variables: ["values"]).result.compile().result
    let row = try JSON.parse(#"{"enabled":true}"#)
    let off = try JSON.parse(#"{"enabled":false}"#)
    let indices = try selection.selectIndices(in: [row, off, row])
    try check("select-indices", indices.result == [0, 2] && indices.completion.populationCount == 3)
    do {
        _ = try selection.withSelection(population: [row, row]) { scope in try scope.next() }
        throw RecipeFailure(id: "selection-prefix-accepted")
    } catch let failure as JSONTransformSelectionFailure {
        try check("selection-incomplete", failure == .incompleteSelection)
    }
}

// RECIPE dsl
func authoredDSL() throws {
    let tenth = try JSONNumber(parsing: "0.1")
    let value = try JSON.makeObject {
        JSONField("id", UInt64(9_007_199_254_740_993))
        JSONField("amount", exactNumber: tenth)
        JSONField("\u{e9}", 1)
        JSONField("e\u{301}", 2)
    }
    try check("dsl-exact-keys", value.objectValue?.count == 4 && value["\u{e9}"] == 1)
    let schema = try JSONObjectSchema {
        JSONProperty("id", required: true) { JSONIntegerSchema() }
        JSONProperty("amount", required: true) { JSONNumberSchema().multipleOf(tenth) }
    }.document()
    let plan = try JSONSchemaCompiler().compile(schema)
    try check("dsl-valid", try JSONSchemaValidator().validate(value, against: plan).isValid)
    let missing = try JSON.makeObject { JSONField("id", 1) }
    try check("dsl-invalid", !(try JSONSchemaValidator().validate(missing, against: plan).isValid))
    let reference = try JSONReference("https://not-supplied.invalid/schema").document()
    do {
        _ = try JSONSchemaCompiler().compile(reference)
        throw RecipeFailure(id: "dsl-network-fetch")
    } catch let failure as JSONSchemaCompilationFailure {
        try check("dsl-offline-missing-resource", failure.category == .missingResource)
    }
}

// RECIPE canonical-json
func canonicalJSON() throws {
    let left = try JSON.parse(#"{"\ufb33":1.0,"\ud83d\ude00":2,"a":0.1}"#)
    let right = try JSON.parse(#"{"a":0.1,"😀":2,"דּ":1}"#)
    let writer = JSONCanonicalWriter()
    let bytes = try writer.write(left)
    try check("jcs-equal", bytes == writer.write(right))
    try check("jcs-utf16", String(decoding: bytes, as: UTF8.self) == #"{"a":0.1,"😀":2,"דּ":1}"#)
    let large = try JSON.parse("9007199254740993")
    do {
        _ = try writer.write(large)
        throw RecipeFailure(id: "jcs-inexact-accepted")
    } catch let failure as JSONFailure {
        try check("jcs-preserving", failure.category == .conversion && failure.code == .inexactConversion)
    }
    let rounded = try JSONCanonicalWriter(numberPolicy: .rounding).write(large)
    try check("jcs-rounding", String(decoding: rounded, as: UTF8.self) == "9007199254740992")
}

// RECIPE versioned-envelope
func versionedEnvelope() throws {
    let payload = try JSON.parse(#"{"state":"done","id":7.0}"#)
    let versions: [Int64] = [1, 2_147_483_647, 2_147_483_648, 4_294_967_295, 4_294_967_296, 9_007_199_254_740_991]
    for version in versions {
        let envelope = try JSONEnvelope(type: "mcp.task", version: version, payload: payload)
        let encoded = try envelope.encode()
        try check("envelope-pinned-digest-\(version)", encoded.digest == "sha256:87245ae1c062ec8fd5e2ab1ac60fbc44f6822d6176fe850381db1fd6e97c7810")
        try check("envelope-roundtrip-\(version)", JSONEnvelope.decode(encoded.data) == envelope)
    }
    for version in [Int64(0), 9_007_199_254_740_992] {
        do {
            _ = try JSONEnvelope(type: "mcp.task", version: version, payload: payload)
            throw RecipeFailure(id: "envelope-version-accepted")
        } catch let failure as JSONEnvelopeFailure {
            try check("envelope-version-\(version)", failure == .invalidVersion)
        }
    }
    let bad = try JSON.parse(#"{"digest":"sha256:87245ae1c062ec8fd5e2ab1ac60fbc44f6822d6176fe850381db1fd6e97c7810","format":"swift-json-envelope","formatVersion":1,"payload":{"id":8,"state":"done"},"type":"mcp.task","version":3}"#)
    let corrupted = try JSONWriter().write(bad)
    do {
        _ = try JSONEnvelope.decode(corrupted)
        throw RecipeFailure(id: "envelope-corruption-accepted")
    } catch let failure as JSONEnvelopeFailure {
        try check("envelope-corruption", failure == .digestMismatch)
    }
}

// RECIPE structural-difference
func structuralDifference() throws {
    let source = try JSON.parse(#"{"keep":1.0,"drop":2,"items":[1,2,9]}"#)
    let equal = try JSON.parse(#"{"items":[1,2,9],"drop":2,"keep":1}"#)
    let target = try JSON.parse(#"{"keep":1,"items":[1,2,3,9],"new":null}"#)
    try check("diff-exact-equality", JSONPatch.difference(from: source, to: equal).operations.isEmpty)
    let patch = try JSONPatch.difference(from: source, to: target)
    try check("diff-application", patch.applying(to: source) == .document(target))
    try check("diff-deterministic", patch.operations == JSONPatch.difference(from: source, to: target).operations)
    var limits = JSONLimits.balanced
    limits[.operations] = 0
    do {
        _ = try JSONPatch.difference(from: source, to: target, options: .init(limits: limits))
        throw RecipeFailure(id: "diff-budget-accepted")
    } catch let failure as JSONFailure {
        try check("diff-budget", failure.resource?.metric == .operations)
    }
}

// RECIPE visual-difference
func visualDifference() throws {
    let source = try JSON.parse(#"{"<script>":"old","remove":1}"#)
    let target = try JSON.parse(#"{"<script>":"<b>&","add":2}"#)
    let html = String(decoding: try JSONHTMLRenderer().renderDifference(from: source, to: target), as: UTF8.self)
    try check("visual-static", html.contains("script-src 'none'") && !html.contains("<script>"))
    try check("visual-escaped", html.contains("&lt;script&gt;") && html.contains("&lt;b&gt;"))
    try check("visual-markers", html.contains("diff-row diff-added") && html.contains("diff-row diff-removed") && html.contains("diff-row diff-changed"))
    try check("visual-download", html.contains("download=\"patch.json\"") && html.contains("application/json-patch+json"))
}

// RECIPE text-sequence
func textSequence() async throws {
    let values: [JSON] = [1, .string("é"), .null]
    let encoded = try JSONTextSequenceWriter().encode(values)
    try check("seq-framing", Array(encoded) == Array("\u{1e}1\n\u{1e}\"é\"\n\u{1e}null\n".utf8))
    var reader = JSONTextSequence(Chunks(bytes: Array(encoded))).makeAsyncIterator()
    var actual: [JSON] = []
    while let value = try await reader.next() { actual.append(value) }
    try check("seq-roundtrip", actual == values)
    let broken = Array("\u{1e}123\u{1e}true\n".utf8)
    var strict = JSONTextSequence(Chunks(bytes: broken)).makeAsyncIterator()
    do {
        _ = try await strict.next()
        throw RecipeFailure(id: "seq-truncated-accepted")
    } catch let failure as JSONFailure {
        try check("seq-truncated", failure.code == .unexpectedEOF)
    }
    var recovering = JSONTextSequence(Chunks(bytes: broken), options: .init(malformedTexts: .skip)).makeAsyncIterator()
    let recovered = try await recovering.next()
    let end = try await recovering.next()
    try check("seq-recovery", recovered == .boolean(true) && end == nil && recovering.skippedTexts == 1)
    var limits = JSONLimits.balanced
    limits[.totalRecords] = 1
    var bounded = JSONTextSequence(Chunks(bytes: Array(encoded)), options: .init(limits: limits, malformedTexts: .skip)).makeAsyncIterator()
    _ = try await bounded.next()
    do {
        _ = try await bounded.next()
        throw RecipeFailure(id: "seq-budget-accepted")
    } catch let failure as JSONFailure {
        try check("seq-budget", failure.resource?.metric == .totalRecords)
    }
}

// RECIPE jsonpath
func boundedJSONPath() throws {
    let root = try JSON.parse(#"{"items":[{"n":12},{"n":8},{"n":15}]}"#)
    let plan = try JSONPathCompiler().compile("$.items[?@.n >= 10].n")
    let report = try JSONPathEvaluator().evaluate(root, using: plan)
    try check("path-ordered", report.map(\.normalizedPath) == ["$['items'][0]['n']", "$['items'][2]['n']"])
    try check("path-values", report.map(\.value) == [12, 15])
    try check("path-typed", report.first?.location == [.key("items"), .index(0), .key("n")])
    let repeated = try JSONPathCompiler().compile("$.items[0,0].n")
    try check("path-repeats", JSONPathEvaluator().evaluate(root, using: repeated).map(\.value) == [12, 12])
    do {
        _ = try JSONPathCompiler().compile("$[")
        throw RecipeFailure(id: "path-invalid-accepted")
    } catch let failure as JSONPathCompilationFailure {
        try check("path-syntax", failure.reason == .invalidSyntax)
    }
    var limits = JSONLimits.balanced
    limits[.evaluationWorkUnits] = 0
    do {
        _ = try JSONPathEvaluator(limits: limits).evaluate(root, using: plan)
        throw RecipeFailure(id: "path-budget-accepted")
    } catch let failure as JSONFailure {
        try check("path-budget", failure.resource?.metric == .evaluationWorkUnits)
    }
}

// RECIPE detailed-diagnostics
func detailedDiagnostics() throws {
    let plan = try JSONSchemaCompiler().compileRaw(
        JSON.parse(#"{"properties":{"count":{"type":"number"}}}"#))
    let instance = try JSON.parse(#"{"count":"bad"}"#)
    let validator = JSONSchemaValidator()
    let detailed = try validator.validateDetailed(instance, against: plan)
    try check("detailed-verdict", !detailed.isValid && detailed.diagnosticsComplete)
    try check("detailed-basic-parity", validator.validate(instance, against: plan).isValid == detailed.isValid)
    let report = try measured { try detailed.output(statistics: &$0) }
    let bytes = try JSONWriter().write(report.result)
    try check("detailed-output", report.result.objectValue?["valid"] == .boolean(false))
    try check("detailed-output-bytes", report.statistics[.outputBytes] == UInt64(bytes.count))
    var limits = JSONLimits.balanced
    limits[.outputBytes] = UInt64(bytes.count - 1)
    do {
        _ = try detailed.output(limits: limits)
        throw RecipeFailure(id: "detailed-budget-accepted")
    } catch let failure as JSONFailure {
        try check("detailed-budget", failure.resource?.metric == .outputBytes)
    }
    try check("detailed-reuse", detailed.output() == report.result)
}

// RECIPE number-spelling
func numberSpelling() throws {
    let source = #"[1E2,2.50,60000,1e22]"#
    let value = try JSON.parse(source)
    try check("spelling-normalized", JSONWriter().writeString(value) == "[100,2.5,60000,1e+22]")
    try check("spelling-preserved", JSONWriter(options: .init(numberStyle: .preserved)).writeString(value) == source)
    try check("spelling-constructed", JSONWriter().writeString(.number(JSONNumber(integer: 60_000))) == "60000")
    try check("spelling-equality", JSON.parse("1E2") == 100) // Spelling never affects equality.
    let two = try JSONNumber.fromFiniteDouble(2)
    try check("floating-identity", two.isFloatingPoint && !JSONNumber(integer: 2).isFloatingPoint && two == JSONNumber(integer: 2))
    let negativeZero = try JSONParser().decode(Double.self, from: Array("-0.0".utf8))
    try check("negative-zero", negativeZero == 0 && negativeZero.sign == .minus)
    var options = JSONWritingOptions()
    options.limits[.outputBytes] = 4
    do {
        _ = try JSONWriter(options: options).write(.number(JSONNumber(integer: 60_000)))
        throw RecipeFailure(id: "spelling-budget-accepted")
    } catch let failure as JSONFailure {
        try check("spelling-budget", failure.resource?.metric == .outputBytes)
    }
}

// RECIPE codec-statistics
func codecStatistics() throws {
    let parser = JSONParser()
    let text = #"{"n":9007199254740993,"a":null}"#
    let data = Data(text.utf8)
    let bytes = try measured { try parser.parse(Array(data), statistics: &$0) }
    let string = try measured { try parser.parseText(text, statistics: &$0) }
    let mapped = try measured { try parser.parseDocument(data, source: "fixture", statistics: &$0) }
    try check("codec-parity", bytes.result == string.result && bytes.result == parser.parse(data))
    try check("codec-accounting", bytes.statistics[.inputBytes] == UInt64(data.count) && string.statistics[.inputBytes] == UInt64(data.count))
    try check("codec-source-custody", mapped.result.root == bytes.result && mapped.result.sourceBytes == data && mapped.result.source == "fixture" && mapped.result.sourceMap != nil)
    let writer = JSONWriter(options: .init(numberStyle: .preserved))
    let written = try measured { try writer.writeString(mapped.result.root, statistics: &$0) }
    try check("codec-writer", written.result == text && written.statistics[.outputBytes] == UInt64(text.utf8.count))
    var untouched = JSONOperationStatistics()
    do {
        _ = try parser.parseText("[1", statistics: &untouched)
        throw RecipeFailure(id: "codec-truncated-accepted")
    } catch let failure as JSONFailure {
        try check("codec-failure-keeps-statistics", failure.code == .unexpectedEOF && untouched == JSONOperationStatistics())
    }
}

// RECIPE plan-statistics
func planStatistics() throws {
    let plan = try JSONSchemaCompiler().compileRaw(JSON.parse(#"{"type":"integer"}"#))
    let basic = try measured { try plan.validate("not integer", statistics: &$0) }
    let detailed = try plan.validateDetailed("not integer")
    let reported = try measured { try plan.validateDetailed("not integer", statistics: &$0) }
    try check("plan-basic", !basic.result.isValid && basic.statistics[.evaluationWorkUnits] > 0)
    try check("plan-detailed", !detailed.isValid && detailed.output() == reported.result.output())
    try check("plan-valid-reuse", plan.validate(42).isValid)
    let root = try JSON.parse(#"{"a":[null,9007199254740993]}"#)
    let query = try JSONPathCompiler().compile("$.a[0,0,1]")
    let matches = try measured { try query.evaluate(root, statistics: &$0) }
    try check("plan-occurrences", matches.result.map(\.normalizedPath) == ["$['a'][0]", "$['a'][0]", "$['a'][1]"])
    let removal = try JSONPatch(operations: [.remove(path: "")]) // JSONPointer is a string literal.
    let removed = try measured { try removal.applying(to: JSON.null, statistics: &$0) }
    let present = try JSONPatch(operations: []).applying(to: JSON.null)
    try check("plan-patch-removal", removed.result == .removed && removed.statistics[.operations] == 1)
    try check("plan-patch-null", present == .document(.null))
}

// RECIPE typed-location-diagnostic
func typedLocationDiagnostic() throws {
    let document = try JSONParser().parseDocument(Data(#"{"0":[null]}"#.utf8))
    let location: [JSONLocationComponent] = [.key("0"), .index(0)]
    let pointer = try JSONPointer.fromLocation(location)
    let recovered = try pointer.typedLocation(in: document.root)
    let selected = try document.read { try $0.selecting(location: recovered).requiredValue() }
    try check("typed-location-recovery", pointer.string == "/0/0" && recovered == location && selected == .null)
    try check("typed-source-coherence", document.sourceMap != nil && document.replacingRoot(document.root).sourceMap == nil)
    do {
        _ = try document.read { try $0.selecting(location: location + [.key("missing")]) }
        throw RecipeFailure(id: "typed-wrong-kind-accepted")
    } catch let error as JSONAccessFailure {
        let brief = try JSONStructuredDiagnostic.classify(error)
        let located = try error.structuredDiagnostic(includeLocation: true)
        try check("diagnostic-location-opt-in", brief.typedLocation == nil && located.typedLocation == error.path)
        try check("diagnostic-original-authority", located.family == "JSONAccessFailure" && located.code == "wrongKind" && JSONDiagnostic(error).failure == error.cause)
    }
    let navigation = try JSONTraversalFailure.collectionLimitExceeded(limit: 2).structuredDiagnostic()
    try check("diagnostic-typed-adapter", navigation.family == "JSONTraversalFailure" && navigation.resourceLimit == 2)
}

// RECIPE complete-collections
func completeCollections() async throws {
    let records = try await NDJSONValueSequence(Chunks(bytes: Array("1\nnull".utf8))).collectComplete(maximumCount: 2)
    let array = try await JSONTopLevelArraySequence(Chunks(bytes: Array("[1,null]".utf8))).collectComplete(maximumCount: 2)
    try check("complete-stream-values", records.result == [1, .null] && array.result == records.result)
    do {
        _ = try await NDJSONValueSequence(Chunks(bytes: Array("1\n2".utf8))).collectComplete(maximumCount: 1)
        throw RecipeFailure(id: "complete-count-accepted")
    } catch let failure as JSONFailure {
        try check("complete-count-refusal", failure.category == .resource && failure.resource?.metric == .arrayItems)
    }
    do {
        _ = try await JSONTopLevelArraySequence(Chunks(bytes: Array("[1,2".utf8))).collectComplete(maximumCount: 2)
        throw RecipeFailure(id: "complete-truncated-accepted")
    } catch let failure as JSONFailure {
        try check("complete-truncated-refusal", failure.code == .unexpectedEOF)
    }
    let plan = try JSONTransformProgram.compile(".[], .[0]")
    let report = try plan.collectComplete(input: JSON.parse("[1,null]"))
    try check("complete-transform-order", report.result.map(\.value) == [1, .null, 1])
}

// RECIPE rendering-presets
func renderingPresets() throws {
    let input = try JSON.parse("[9007199254740993,null]")
    let staticHTML = try JSONHTMLRenderer(options: .staticSyntax()).renderString(input)
    let interactive = try JSONHTMLRenderer(options: .interactiveInspection()).renderString(input)
    let ordinary = try JSONHTMLRenderer(options: .init()).renderString(input)
    try check("preset-static-exact", staticHTML.contains("9007199254740993") && !staticHTML.contains("<script"))
    try check("preset-interactive-default", interactive == ordinary)
}

// RECIPE numeric-error-location
func numericErrorLocation() throws {
    let text = #"{"a":01}"#
    do {
        _ = try JSONParser().parse(text)
        throw RecipeFailure(id: "numeric-invalid-accepted")
    } catch let failure as JSONFailure {
        try check("numeric-token-start", failure.category == .syntax && failure.code == .invalidNumber && failure.location?.byteOffset == 5 && failure.resource == nil)
        try check("numeric-location-opt-in", failure.structuredDiagnostic().sourceLocation == nil && failure.structuredDiagnostic(includeLocation: true).sourceLocation == failure.location)
    }
    do {
        _ = try JSONNumber(parsing: "01")
        throw RecipeFailure(id: "numeric-standalone-accepted")
    } catch let failure as JSONFailure {
        try check("numeric-standalone-unlocated", failure.code == .invalidNumber && failure.location == nil)
    }
    var limits = JSONLimits.balanced
    limits[.numericWorkUnits] = 1
    do {
        _ = try JSONParser(options: .init(limits: limits)).parse("01")
        throw RecipeFailure(id: "numeric-resource-accepted")
    } catch let failure as JSONFailure {
        try check("numeric-resource-identity", failure.category == .resource && failure.code == .limitExceeded && failure.resource?.metric == .numericWorkUnits && failure.location == nil)
    }
}

// RECIPE separated-scalar-eof
func separatedScalarEOF() async throws {
    let options = JSONStreamingOptions(framing: .whitespaceSeparatedValues)
    var values: [JSON] = []
    for try await value in JSONValueSequence(Chunks(bytes: Array("0 -2.5".utf8)), options: options) { values.append(value) }
    let second = try JSON.parse("-2.5")
    try check("scalar-eof-preserved", values == [0, second])
    var emptyTail: [JSON] = []
    for try await value in JSONValueSequence(Chunks(bytes: Array("0 \t\r\n".utf8)), options: options) { emptyTail.append(value) }
    try check("scalar-empty-tail", emptyTail == [0])
    var bad = JSONValueSequence(Chunks(bytes: Array("0 01".utf8)), options: options).makeAsyncIterator()
    let prefix = try await bad.next()
    try check("scalar-prefix", prefix == 0)
    do {
        _ = try await bad.next()
        throw RecipeFailure(id: "scalar-malformed-discarded")
    } catch let failure as JSONFailure {
        try check("scalar-malformed-refusal", failure.code == .invalidNumber && failure.location?.byteOffset == 2)
    }
    let terminal = try await bad.next()
    try check("scalar-malformed-terminal", terminal == nil)
    var truncated = JSONValueSequence(Chunks(bytes: Array("0 nu".utf8)), options: options).makeAsyncIterator()
    let initial = try await truncated.next()
    try check("scalar-truncated-prefix", initial == 0)
    do {
        _ = try await truncated.next()
        throw RecipeFailure(id: "scalar-truncated-discarded")
    } catch let failure as JSONFailure {
        try check("scalar-truncated-refusal", failure.code == .unexpectedEOF && failure.location?.byteOffset == 4)
    }
    let afterError = try await truncated.next()
    try check("scalar-truncated-terminal", afterError == nil)
}

// RECIPE numeric-budget-tuning
func numericBudgetTuning() throws {
    let text = "[[0,0.123456],[1,1.623456]]"
    let ordinary = try measured { try JSONParser().parseText(text, statistics: &$0) }
    var tuned = JSONLimits.balanced
    tuned[.numericWorkUnits] = JSONLimits.offline[.numericWorkUnits]
    tuned[.workUnits] = JSONLimits.offline[.workUnits]
    let otherMetrics = JSONResourceMetric.allCases.filter { $0 != .numericWorkUnits && $0 != .workUnits }
    try check("tuned-other-caps-preserved", otherMetrics.allSatisfy { tuned[$0] == JSONLimits.balanced[$0] })
    let report = try measured { try JSONParser(options: .init(limits: tuned)).parseText(text, statistics: &$0) }
    try check("tuned-accounting-preserved", report.result == ordinary.result && report.statistics == ordinary.statistics)
    // The counter is implementation-defined; measure again after a library update.
    let units = ordinary.statistics[.numericWorkUnits]
    try check("tuned-numeric-work", units > 0 && ordinary.statistics[.workUnits] >= units)
    var exact = JSONLimits.balanced
    exact[.numericWorkUnits] = units
    try check("numeric-inclusive-boundary", JSONParser(options: .init(limits: exact)).parse(text) == ordinary.result)
    exact[.numericWorkUnits] -= 1
    do {
        _ = try JSONParser(options: .init(limits: exact)).parse(text)
        throw RecipeFailure(id: "numeric-boundary-accepted")
    } catch let failure as JSONFailure {
        try check("numeric-adjacent-refusal", failure.resource?.metric == .numericWorkUnits && failure.resource?.limit == units - 1 && failure.resource?.attemptedUsage == units)
    }
}

// RECIPE sha256
func sha256Digests() throws {
    let expected = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" // FIPS 180-4 "abc"
    try check("sha-one-shot", JSONSHA256.digest(Array("abc".utf8)).hexadecimal == expected)
    var hash = try JSONSHA256()
    try hash.update(Array("a".utf8))
    try hash.update(Array("bc".utf8))
    let digest = try hash.finalize()
    try check("sha-incremental", digest == JSONSHA256Digest(hexadecimal: expected) && digest.bytes.count == 32)
    let left = try JSONCanonicalWriter().write(JSON.parse(#"{"b":1,"a":2}"#))
    let right = try JSONCanonicalWriter().write(JSON.parse(#"{"a":2,"b":1.0}"#))
    try check("sha-canonical", JSONSHA256.digest(left) == JSONSHA256.digest(right))
}

// RECIPE preview-model
func previewModel() throws {
    let value = try JSON.parse(##"{"color":"#336699","text":"**bold**","n":1}"##)
    let model = try JSONHTMLPreviewModel(value)
    try check("preview-preorder", model.values.count == 4 && model.issues.isEmpty) // Root, then three members.
    if case .color(let color) = model.values[1].content {
        try check("preview-color", color.red == 0x33 && color.green == 0x66 && color.blue == 0x99)
    } else { throw RecipeFailure(id: "preview-color-missing") }
    try check("preview-inline", model.values[2].content == .inlineText([.strong([.text("bold")])]))
    let syntax = try JSONHTMLPreviewModel(value, options: .init(layout: .syntax))
    try check("preview-follows-options", syntax.values.allSatisfy { $0.content == .literal })
}

// RECIPE jsonc-input
func jsoncInput() throws {
    let text = "{\"port\": 8080, /* local */ \"tags\": [\"a\",],} // end"
    do {
        _ = try JSON.parse(text)
        throw RecipeFailure(id: "jsonc-accepted-by-default")
    } catch let failure as JSONFailure {
        try check("jsonc-strict-default", failure.category == .syntax)
    }
    let parser = JSONParser(options: .init(syntax: .jsonc))
    try check("jsonc-opt-in", parser.parse(text) == ["port": 8080, "tags": ["a"]])
    do {
        _ = try parser.parse("{} /* open")
        throw RecipeFailure(id: "jsonc-open-comment-accepted")
    } catch let failure as JSONFailure {
        try check("jsonc-unterminated", failure.code == .unterminatedComment)
    }
}

// RECIPE value-access
func valueAccess() throws {
    let user: JSON = ["name": "Ada", "age": 36, "tags": ["math"], "note": nil]
    try check("access-subscripts", user["tags"]?[0] == "math" && user[pointer: "/tags/0"] == "math" && user["age"]?.intValue == 36)
    try check("access-null-vs-missing", user["note"] == .some(.null) && user["missing"] == nil)
    try check("access-description", user.description == #"{"name":"Ada","age":36,"tags":["math"],"note":null}"#)
    let amount = try JSON.parse("9007199254740993")
    try check("access-lossy-double", amount.intValue == 9_007_199_254_740_993 && amount.doubleValue == 9_007_199_254_740_992)
    try check("access-number-order", JSONNumber(parsing: "0.1") < JSONNumber(parsing: "0.10000000000000001"))
}

// RECIPE foundation-coding
func foundationCoding() throws {
    struct Event: Codable, Equatable { var eventID: Int; var startedAt: Date; var price: Decimal }
    var decoder = JSON.Decoder() // A Sendable struct: declare it with var.
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .iso8601
    let bytes = Data(#"{"event_id":7,"started_at":"1970-01-01T00:01:00Z","price":19.90}"#.utf8)
    let event = try decoder.decode(Event.self, from: bytes)
    try check("coding-strategies", event == Event(eventID: 7, startedAt: Date(timeIntervalSince1970: 60), price: Decimal(string: "19.9")!))
    var encoder = JSON.Encoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    try check("coding-output", String(decoding: encoder.encode(event), as: UTF8.self) == #"{"event_id":7,"price":19.9,"started_at":"1970-01-01T00:01:00.000Z"}"#) // ISO dates are written with milliseconds.
    try check("coding-one-liner", JSON.decode([UInt64].self, from: Array("[9007199254740993]".utf8)) == [9_007_199_254_740_993])
    do {
        _ = try JSON.decode(Event.self, from: Array("{}".utf8))
        throw RecipeFailure(id: "coding-missing-accepted")
    } catch is DecodingError {
        try check("coding-model-failure", true) // Syntax and quota failures stay JSONFailure.
    }
}

// RECIPE direct-model
struct Point: Equatable { var x: Double; var label: String? }
extension Point: JSONDecodable, JSONEncodable { // @JSONCodable from Swift-JSON-Macros writes this for you.
    static let fields = JSONFieldTable(["x", "label"])
    static func decode(from reader: inout JSONReader) throws -> Point {
        var x: Double?, label: String?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: x = try reader.decode(Double.self)
            case 1: label = try reader.decodeNil() ? nil : reader.decode(String.self)
            default: try reader.skipValue()
            }
        }
        guard let x else { throw reader.missingField(0, in: fields) }
        return Point(x: x, label: label)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields)
        try emitter.encode(x)
        if let label {
            try emitter.writeKey(1, in: Self.fields)
            try emitter.encode(label)
        }
        try emitter.endObject()
    }
}
func directModel() throws {
    let bytes = Array(#"{"label":"a","x":1.5,"extra":[1]}"#.utf8)
    let point = try JSONParser().decode(Point.self, from: bytes)
    try check("direct-decode", point == Point(x: 1.5, label: "a"))
    try check("direct-encode", String(decoding: JSONWriter().encode(point), as: UTF8.self) == #"{"x":1.5,"label":"a"}"#)
    var strict = JSONCodingOptions()
    strict.unknownMembers = .reject
    do {
        _ = try JSONParser().decode(Point.self, from: bytes, coding: strict)
        throw RecipeFailure(id: "direct-unknown-accepted")
    } catch is DecodingError { try check("direct-unknown-rejected", true) }
    do {
        _ = try JSONParser().decode(Point.self, from: Array("{}".utf8))
        throw RecipeFailure(id: "direct-missing-accepted")
    } catch DecodingError.keyNotFound(let key, _) { try check("direct-missing", key.stringValue == "x") }
}

// RECIPE typed-cancellation
func typedCancellation() async throws {
    do {
        _ = try JSONParser().parse("[1,]")
        throw RecipeFailure(id: "typed-syntax-accepted")
    } catch let failure as JSONFailure {
        switch failure.code { // Codes are open since 2.0: always keep a default.
        case .duplicateKey, .unexpectedEOF: throw RecipeFailure(id: "typed-code")
        default: try check("typed-open-codes", failure.category == .syntax && !failure.isCancellation)
        }
    }
    let task = Task { () -> Bool in
        withUnsafeCurrentTask { $0?.cancel() }
        do throws(JSONFailure) { // Inside a closure, name the type; a function body infers it.
            _ = try JSONParser().parse("[1,2,3]")
            return false
        } catch { return error.isCancellation && error.code == .cancelled } // Not CancellationError.
    }
    let cancelled = await task.value
    try check("typed-cancellation", cancelled)
}

// RECIPE byte-streams
func byteStreams() async throws {
    try check("bytes-input", JSONParser().parse("x[1]".utf8.dropFirst()) == [1])
    var buffer = Array("data: ".utf8)
    try JSONWriter().write([1, nil], into: &buffer)
    try check("bytes-append", String(decoding: buffer, as: UTF8.self) == "data: [1,null]")
    struct Item: Decodable, Equatable { var id: Int }
    let source = AsyncStream<[UInt8]> { stream in // Any JSONByteBlock: UInt8, [UInt8], ArraySlice, Data.
        for part in [#"{"id":1}"#, "\n{\"i", #"d":2}"#] { stream.yield(Array(part.utf8)) }
        stream.finish()
    }
    var ids: [Int] = []
    for try await item in NDJSONValueSequence(source).decoded(as: Item.self) { ids.append(item.id) }
    try check("bytes-decoded-stream", ids == [1, 2])
    var written: [UInt8] = []
    for try await chunk in JSONAsyncWriter().chunks(of: ["a": [1, 2]]) { written += chunk }
    try check("bytes-chunked-output", written == Array(#"{"a":[1,2]}"#.utf8))
}

// RECIPE foundation-graph
func foundationGraph() throws {
    let graph: [String: Any] = ["id": UInt64(9_007_199_254_740_993), "done": false, "tags": ["a", NSNull()]]
    let value = try JSON(foundationObject: graph)
    try check("graph-exact", value["id"] == 9_007_199_254_740_993 && value["done"] == false && value["tags"] == ["a", nil])
    let back = try value.foundationObject() as? [String: Any]
    try check("graph-roundtrip", back?["id"] as? Int == 9_007_199_254_740_993)
}

// RECIPE guided-generation
func guidedGeneration() throws {
    // The profile check runs on every platform; GenerationSchema(jsonSchema:) needs Apple's FoundationModels.
    let schema = try JSON.parse(#"{"type":"object","properties":{"name":{"type":"string"}},"required":["name"],"additionalProperties":false}"#)
    try JSONGenerationSchemaProfile.check(schema)
    try check("generation-admitted", true)
    do {
        try JSONGenerationSchemaProfile.check(JSON.parse(#"{"type":"object","properties":{},"required":[]}"#))
        throw RecipeFailure(id: "generation-open-object-accepted")
    } catch let failure as JSONGenerationFailure {
        try check("generation-refused", failure.reason == .unsupportedSchema)
    }
}

// RECIPE computed-changes
func computedChanges() throws {
    let source = try JSON.parse(#"[{"id":"a","n":1},{"id":"b","n":2},{"id":"c","n":3}]"#)
    let target = try JSON.parse(#"[{"id":"c","n":3},{"id":"a","n":1},{"id":"b","n":2}]"#)
    let matched = try JSONPatch.difference(from: source, to: target, matching: .key("id"))
    try check("changes-moved-record", matched.operations == [.move(from: "/2", path: "/0")])
    try check("changes-matched-applies", matched.applying(to: source) == .document(target))
    let before: JSON = ["keep": 1, "drop": 2]
    let after: JSON = ["keep": 1, "add": "x"]
    let merge = try JSONMergePatch.difference(from: before, to: after)
    try check("changes-merge", merge.applying(to: before) == after)
    do {
        _ = try JSONMergePatch.difference(from: before, to: ["keep": nil])
        throw RecipeFailure(id: "changes-null-accepted")
    } catch let failure as JSONFailure {
        try check("changes-merge-null", failure.code == .unrepresentableNull) // null means removal in RFC 7396.
    }
}

// RECIPE i-json
func interoperableJSON() throws {
    let parser = JSONParser(options: .init(interoperability: .iJSON))
    try check("i-json-accepted", parser.parse("[0.1,1e2]") == JSON.parse("[0.1,100]"))
    for text in ["9007199254740993", "1e400", #""\uffff""#] {
        do {
            _ = try parser.parse(text)
            throw RecipeFailure(id: "i-json-lossy-accepted")
        } catch let failure as JSONFailure {
            guard failure.category == .interoperability else { throw RecipeFailure(id: "i-json-category") }
        }
    }
    try check("i-json-refused", JSON.parse("9007199254740993").intValue == 9_007_199_254_740_993) // Off by default.
}

// RECIPE command-library
func commandLibrary() async throws {
    let store = #"{"book":[{"title":"Sayings","price":8.95},{"title":"Sword","price":12.99}]}"#
    let matches = try await JSONCommand.jsonPath("$.book[?@.price < 10].title").run(on: store).get().jsonPathMatches()
    try check("command-output", matches.map(\.path) == ["$['book'][0]['title']"] && matches.first?.value == "Sayings")
    let invalid = await JSONCommand.validate(schema: Array(#"{"required":["id"]}"#.utf8)).run(on: "{}")
    try check("command-invalid", invalid.exitStatus == 1 && invalid.failure == nil) // A verdict, not a failure.
    let broken = await JSONCommand.jsonPath("$[").run(on: store)
    try check("command-failure", broken.exitStatus == 3 && broken.failure?.category == .compile)
}

// RECIPE schema-inference
func schemaInference() throws {
    let samples = [try JSON.parse(#"{"id":1,"name":"Ada"}"#), try JSON.parse(#"{"id":2,"name":null,"tags":["x"]}"#)]
    var options = JSONSchemaInferenceOptions()
    options.closesObjects = true // Enums, bounds and examples copy data into the schema and stay off by default.
    let schema = try JSONSchemaInference.infer(from: samples, options: options)
    try check("infer-required", schema.raw["required"] == ["id", "name"] && schema.raw["additionalProperties"] == false)
    let plan = try JSONSchemaCompiler().compile(schema)
    try check("infer-samples-valid", samples.allSatisfy { (try? plan.validate($0).isValid) == true })
    try check("infer-rejects-other", !plan.validate(["id": "1", "name": "Ada"]).isValid)
}

// RECIPE swift-types
func swiftTypes() throws {
    let schema = try JSONSchemaInference.infer(from: [JSON.parse(#"{"id":1,"first_name":"Ada"}"#), JSON.parse(#"{"id":2}"#)])
    let source = try JSONSwiftGenerator(options: .init(rootName: "User")).source(for: schema)
    try check("types-model", source.contains("struct User: Codable") && source.contains("var id: Int\n") && source.contains("var firstName: String?\n"))
    try check("types-names", source.contains(#"case firstName = "first_name""#))
}

// RECIPE provider-schema
func providerSchema() throws {
    let closed = try JSONSchemaDocument(JSON.parse(#"{"type":"object","properties":{"city":{"type":"string"}},"required":["city"],"additionalProperties":false}"#))
    let tool = try JSONProviderSchema(profile: .anthropicMessagesToolV1).fragment(closed, name: "weather", description: "Look up weather")
    try check("provider-fragment", tool["name"] == "weather" && tool["input_schema"] == closed.raw)
    let open = try JSONSchemaDocument(JSON.parse(#"{"type":"object","properties":{"city":{"type":"string"}}}"#))
    let bridge = JSONProviderSchema(profile: .openAIResponsesFormatV1)
    let report = try bridge.check(open)
    try check("provider-check", !report.isCompatible && report.issues.contains { $0.code == .closedObjectRequired })
    do {
        _ = try bridge.fragment(open, name: "weather")
        throw RecipeFailure(id: "provider-incompatible-accepted")
    } catch JSONSchemaProviderFailure.incompatible(let issues) {
        try check("provider-refusal", issues.issues.map(\.code) == report.issues.map(\.code)) // Checked locally; nothing is sent.
    }
}

// RECIPE earlier-drafts
func earlierDrafts() throws {
    let document = try JSONSchemaDocument(JSON.parse(#"{"$schema":"http://json-schema.org/draft-07/schema#","dependencies":{"card":["address"]}}"#))
    do {
        _ = try JSONSchemaCompiler().compile(document)
        throw RecipeFailure(id: "draft-accepted-by-default")
    } catch let failure as JSONSchemaCompilationFailure { try check("draft-refused-by-default", failure.category == .dialect) }
    var options = JSONSchemaOptions()
    options.compatibility = [.historicDialects, .legacyDependencies]
    let plan = try JSONSchemaCompiler(options: options).compile(document)
    try check("draft-dependencies", plan.validate(["card": 1, "address": "x"]).isValid && !plan.validate(["card": 1]).isValid)
}

@main struct Consumer {
    static func main() async throws {
        try exactPresence()
        try nativeNumbers()
        try schemaEvaluation()
        try certifiedExamples()
        try await chunkedNDJSON()
        try navigationCoverage()
        try stagedPatch()
        try inertHTML()
        try await locatedRootArray()
        try shapeAndSnapshot()
        try orderedBatch()
        try configuredStore()
        try boundedTransform()
        try authoredDSL()
        try canonicalJSON()
        try versionedEnvelope()
        try structuralDifference()
        try visualDifference()
        try await textSequence()
        try boundedJSONPath()
        try detailedDiagnostics()
        try numberSpelling()
        try codecStatistics()
        try planStatistics()
        try typedLocationDiagnostic()
        try await completeCollections()
        try renderingPresets()
        try numericErrorLocation()
        try await separatedScalarEOF()
        try numericBudgetTuning()
        try sha256Digests()
        try previewModel()
        try jsoncInput()
        try valueAccess()
        try foundationCoding()
        try directModel()
        try await typedCancellation()
        try await byteStreams()
        try foundationGraph()
        try guidedGeneration()
        try computedChanges()
        try interoperableJSON()
        try await commandLibrary()
        try schemaInference()
        try swiftTypes()
        try providerSchema()
        try earlierDrafts()
        print("KIT_RECIPES passed recipes=47 libraries=15")
    }
}
