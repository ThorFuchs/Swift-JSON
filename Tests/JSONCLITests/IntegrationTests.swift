// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONSchema
@testable import JSONFilterRuntime
@testable import JSONCLIEngine
@testable import JSONCLIHost

private func integrationDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cli-integration-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
}
@Test func cliStreamArrayCompletionIsRequiredBeforeAtomicInstallation() throws {
    let root = try integrationDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("input.json"), output = root.appendingPathComponent("output.json")
    try Data("[1,{\"n\":9007199254740993},null]".utf8).write(to: input)
    var context = try CLIJobContext()
    let arguments = try CLIArguments(["stream", "array", input.path, "--output", output.path], context: &context)
    #expect(try CLIStreamCommand.run(arguments, host: CLIProcessHost(), context: &context) == 0)
    #expect(try Data(contentsOf: output) == Data("1\n{\"n\":9007199254740993}\nnull\n".utf8))
    #expect(context.used(.totalRecords) == 3 && context.committedResults == 3)
    #expect(context.used(.collectionValues) == 0)
    try Data("[1,2] garbage".utf8).write(to: input)
    var failed = try CLIJobContext()
    let retry = try CLIArguments(["stream", "array", input.path, "--output", output.path, "--overwrite"], context: &failed)
    #expect(throws: JSONFailure.self) { _ = try CLIStreamCommand.run(retry, host: CLIProcessHost(), context: &failed) }
    #expect(failed.committedResults == 0 && failed.used(.totalResults) == 2)
    #expect(try Data(contentsOf: output) == Data("1\n{\"n\":9007199254740993}\nnull\n".utf8))
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["input.json", "output.json"])
}
@Test func cliStreamCheckRequiresStrictPhysicalLinesAndWholeFileEOF() throws {
    let root = try integrationDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("records.ndjson"), output = root.appendingPathComponent("summary.json")
    try Data("1\r\n{\"a\":null}\n".utf8).write(to: input)
    var context = try CLIJobContext()
    let arguments = try CLIArguments(["stream", "check", input.path, "--framing", "ndjson", "--output", output.path], context: &context)
    #expect(try CLIStreamCommand.run(arguments, host: CLIProcessHost(), context: &context) == 0)
    let summary = try JSONParser().parse(Array(Data(contentsOf: output)))
    #expect(summary == (try JSONParser().parse(#"{"completed":true,"inputRecords":2}"#)))
    for text in ["1\n\n2\n", "1\n{", "1\n2 x\n"] {
        try Data(text.utf8).write(to: input)
        var failed = try CLIJobContext()
        let retry = try CLIArguments(["stream", "check", input.path, "--framing", "ndjson", "--output", output.path, "--overwrite"], context: &failed)
        #expect(throws: JSONFailure.self) { _ = try CLIStreamCommand.run(retry, host: CLIProcessHost(), context: &failed) }
        #expect(failed.used(.totalResults) == 0 && failed.committedResults == 0)
    }
}
@Test func cliSchemaCheckCompilesOfflineResourcesAndDoesNotValidateAnInstance() throws {
    let root = try integrationDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let schema = root.appendingPathComponent("schema.json"), resource = root.appendingPathComponent("resource.json"), output = root.appendingPathComponent("metadata.json")
    try Data(#"{"$ref":"https://example.test/integer"}"#.utf8).write(to: schema)
    try Data(#"{"type":"integer"}"#.utf8).write(to: resource)
    var context = try CLIJobContext()
    let arguments = try CLIArguments(["schema", "check", schema.path, "--resource", "https://example.test/integer=" + resource.path, "--output", output.path], context: &context)
    #expect(try CLISchemaCommand.run(arguments, host: CLIProcessHost(), context: &context) == 0)
    guard case .object(let metadata) = try JSONParser().parse(Array(Data(contentsOf: output))) else { Issue.record("Missing completed metadata"); return }
    #expect(metadata[JSONKey("completed")] == .boolean(true) && metadata[JSONKey("schemaKind")] == .string("object"))
    #expect(metadata[JSONKey("valid")] == nil)
    var missing = try CLIJobContext()
    let missingArguments = try CLIArguments(["schema", "check", schema.path, "--output", output.path, "--overwrite"], context: &missing)
    #expect(throws: JSONSchemaCompilationFailure.self) { _ = try CLISchemaCommand.run(missingArguments, host: CLIProcessHost(), context: &missing) }
    try Data("false".utf8).write(to: schema)
    var boolean = try CLIJobContext()
    let booleanArguments = try CLIArguments(["schema", "check", schema.path, "--output", output.path, "--overwrite"], context: &boolean)
    #expect(try CLISchemaCommand.run(booleanArguments, host: CLIProcessHost(), context: &boolean) == 0)
}
@Test func cliStreamNestedCodecWorkIsCumulativeAcrossRecordsAndEncoding() throws {
    let root = try integrationDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("input.jsons"), output = root.appendingPathComponent("output.jsons")
    try Data("1 2 3 4".utf8).write(to: input)
    var measured = try CLIJobContext()
    let arguments = try CLIArguments(["stream", "cat", input.path, "--output", output.path], context: &measured)
    #expect(try CLIStreamCommand.run(arguments, host: CLIProcessHost(), context: &measured) == 0)
    let work = measured.used(.totalWorkUnits)
    var limits = CLILimits(); limits[.totalWorkUnits] = work - 1
    var bounded = try CLIJobContext(limits: limits)
    let retry = try CLIArguments(["stream", "cat", input.path, "--output", output.path, "--overwrite"], context: &bounded)
    do { _ = try CLIStreamCommand.run(retry, host: CLIProcessHost(), context: &bounded); Issue.record("Expected cumulative exhaustion") }
    catch { #expect(CLIDiagnostics.classify(error).exit == 6) }
    #expect(bounded.committedResults == 0)
    #expect(try Data(contentsOf: output) == Data("1\n2\n3\n4\n".utf8))
}
@Test func cliHelpVersionAndProviderAvailabilityAreTruthful() throws {
    for argv in [["render", "--presentation", "bogus"], ["render", "--format", "text", "--theme", "dark"], ["query", "--input-framing", "bogus", "("]] {
        var context = try CLIJobContext()
        #expect(throws: CLIError.self) { _ = try CLIArguments(argv, context: &context) }
        #expect(context.used(.totalInputBytes) == 0)
    }
    #expect(try CLIHelp.text(for: "stream").contains("closing syntax"))
    #expect(try CLIHelp.text(for: "schema").contains("openai-format"))
    #expect(throws: CLIError.self) { _ = try CLIHelp.text(for: "server") }
    var context = try CLIJobContext()
    let arguments = try CLIArguments(["schema", "provider", "apple-check", "not-opened.json", "--name", "sample"], context: &context)
    do { _ = try CLISchemaCommand.run(arguments, host: CLIProcessHost(), context: &context); Issue.record("Prerequisite is not integrated") }
    catch let error as CLIError { #expect(error.exit == 2 && error.code == "capabilityUnavailable") }
    #expect(context.used(.totalInputBytes) == 0)
    let version = try JSONParser().parse(CLIHelp.versionJSON)
    guard case .object(let metadata) = version else { Issue.record("Expected native JSON metadata"); return }
    #expect(metadata[JSONKey("revisionKind")] == .string("source-sha256"))
    #expect(metadata[JSONKey("revision")] == .string(CLIBuildIdentity.revision))
    #expect(metadata[JSONKey("platform")] != nil && metadata[JSONKey("architecture")] != nil)
}

@Test func cliAwaitedSinkHandlesShortWritesNoProgressAndCancellationBeforeFurtherHandoffs() async throws {
    var context = try CLIJobContext()
    let source = Array("exact 🦊 bytes".utf8)
    var accepted: [UInt8] = [], calls = 0
    try CLISinkTransfer.writeAll(count: source.count, context: &context) { range, _ in
        calls += 1
        if calls == 1 { return nil } // readiness retry precedes the first handoff.
        let count = min(2, range.count)
        accepted.append(contentsOf: source[range.lowerBound..<(range.lowerBound + count)])
        return count
    }
    #expect(accepted == source && calls > 2)
    var failed = try CLIJobContext(), failedCalls = 0
    do {
        try CLISinkTransfer.writeAll(count: 5, context: &failed) { _, _ in
            failedCalls += 1
            return failedCalls == 1 ? 2 : 0
        }
        Issue.record("Expected no-progress failure")
    } catch let error as CLIError { #expect(error.exit == 7 && error.code == "noProgress") }
    #expect(failedCalls == 2)
    #expect(throws: CLIError.self) { try failed.checkpoint() }
    let task = Task {
        var context = try CLIJobContext(), calls = 0
        do {
            try CLISinkTransfer.writeAll(count: 10, context: &context) { _, _ in
                calls += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return 1
            }
            Issue.record("Expected cancellation")
        } catch let cancellation as JSONFailure where cancellation.isCancellation { }
        #expect(calls == 1)
        #expect(throws: JSONFailure.cancelled) { try context.checkpoint() }
    }
    try await task.value
}

@Test func cliPatch121NumericDiagnostic() throws {
    do { _ = try JSON.parse(#"{"a":01}"#); Issue.record("Accepted malformed number") }
    catch let failure as JSONFailure {
        let diagnostic = CLIDiagnostics.classify(failure)
        #expect(diagnostic.category == .input && diagnostic.code == "invalidNumber" && diagnostic.byteOffset == 5)
        #expect(diagnostic.metric == nil)
    }
}

@Test func cliVersionIsDeterministicAndNeedsNoRepositoryOrInput() throws {
    let metadata = try JSONParser().parse(CLIHelp.versionJSON)
    #expect(try metadata.requiredMember("version") == .string("2.0.0-beta.1"))
    #expect(try metadata.requiredMember("revisionKind") == .string("source-sha256"))
    let revision = try #require(try metadata.requiredMember("revision").stringValue)
    #expect(revision.hasPrefix("sha256:") && revision.utf8.count == 71)
    #expect(revision.dropFirst(7).utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) })
    var context = try CLIJobContext()
    _ = try CLIArguments(["--version", "--json"], context: &context)
    #expect(context.used(.totalInputBytes) == 0)
}
@Test func cliJSONCFlagReadsCommentedInputsAndWritesStrictJSON() throws {
    let root = try integrationDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("settings.jsonc"), output = root.appendingPathComponent("out.json")
    try Data("// editor settings\n{\n  \"tabs\": 4, /* spaces */\n  \"files\": [\"a\", \"b\",],\n}\n".utf8).write(to: input)
    var context = try CLIJobContext()
    let format = try CLIArguments(["format", "--compact", "--jsonc", input.path, "--output", output.path], context: &context)
    #expect(try CLIEngine.execute(format, host: CLIProcessHost(), context: &context) == 0)
    #expect(try Data(contentsOf: output) == Data("{\"tabs\":4,\"files\":[\"a\",\"b\"]}\n".utf8))
    var strict = try CLIJobContext()
    let rejected = try CLIArguments(["format", "--compact", input.path, "--output", output.path, "--overwrite"], context: &strict)
    #expect(throws: JSONFailure.self) { _ = try CLIEngine.execute(rejected, host: CLIProcessHost(), context: &strict) }

    try Data("1 // one\n2/* two */3\n// end".utf8).write(to: input)
    var stream = try CLIJobContext()
    let cat = try CLIArguments(["stream", "cat", "--jsonc", input.path, "--output", output.path, "--overwrite"], context: &stream)
    #expect(try CLIEngine.execute(cat, host: CLIProcessHost(), context: &stream) == 0)
    #expect(try Data(contentsOf: output) == Data("1\n2\n3\n".utf8))
    #expect(stream.used(.totalRecords) == 3)

    try Data("[ /* rows */ {\"id\": 1}, {\"id\": 2}, ]".utf8).write(to: input)
    var query = try CLIJobContext()
    let path = try CLIArguments(["jsonpath", "$[*].id", "--jsonc", input.path, "--output", output.path, "--overwrite"], context: &query)
    #expect(try CLIEngine.execute(path, host: CLIProcessHost(), context: &query) == 0)
    #expect(try Data(contentsOf: output) == Data("{\"path\":\"$[0]['id']\",\"value\":1}\n{\"path\":\"$[1]['id']\",\"value\":2}\n".utf8))
}
