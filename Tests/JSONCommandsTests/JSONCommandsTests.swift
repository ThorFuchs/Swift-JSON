// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONCommands

private let store = #"{"store":{"book":[{"author":"Rees","price":8.95},{"author":"Waugh","price":12.99}]},"n":100}"#

@Test func formatWritesTheCLIBytes() async throws {
    let result = try await JSONCommand.format().run(on: #"{"b":[1,2],"a":1.50}"#).get()
    #expect(result.exitStatus == 0 && result.diagnostics.isEmpty)
    #expect(result.outputText == "{\n  \"b\": [\n    1,\n    2\n  ],\n  \"a\": 1.50\n}\n")
    let compact = try await JSONCommand.format(.compact, sortKeys: true).run(on: #"{"b":true, "a":null}"#).get()
    #expect(compact.outputText == "{\"a\":null,\"b\":true}\n")
    let tabs = try await JSONCommand.format(.tabs).run(on: "[1]").get()
    #expect(tabs.outputText == "[\n\t1\n]\n")
}

@Test func pointerSelectsAndReportsMissingWithStatusFour() async throws {
    #expect(try await JSONCommand.pointer("/store/book/1/author").run(on: store).get().outputText == "\"Waugh\"\n")
    let missing = await JSONCommand.pointer("/nope", allowMissing: true).run(on: store)
    #expect(missing.exitStatus == 4 && missing.output.isEmpty && missing.failure == nil)
    let failed = await JSONCommand.pointer("/nope").run(on: store)
    #expect(failed.exitStatus == 5 && failed.failure?.category == .input)
    #expect(failed.diagnosticsText == "swift-json: input: \(failed.failure!.code)\n")
    #expect(throws: JSONCommandFailure.self) { try failed.get() }
}

@Test func jsonPathReturnsNormalizedPathsAndExactValues() async throws {
    let result = try await JSONCommand.jsonPath("$.store.book[*].price").run(on: store).get()
    #expect(result.outputText == "{\"path\":\"$['store']['book'][0]['price']\",\"value\":8.95}\n{\"path\":\"$['store']['book'][1]['price']\",\"value\":12.99}\n")
    let matches = try result.jsonPathMatches()
    #expect(matches.map(\.path) == ["$['store']['book'][0]['price']", "$['store']['book'][1]['price']"])
    #expect(matches[0].value == (try JSONParser().parse("8.95")))
    let invalid = await JSONCommand.jsonPath("$[").run(on: store)
    #expect(invalid.exitStatus == 3 && invalid.failure?.category == .compile && invalid.failure!.code.hasPrefix("jsonpath."))
}

@Test func queryRunsFiltersWithVariablesAndRawOutput() async throws {
    var options = JSONCommand.QueryOptions()
    options.rawOutput = true
    options.variables = ["who": "Rees"]
    let result = try await JSONCommand.query(#".store.book[] | select(.author == $who) | .author"#, options: options).run(on: store).get()
    #expect(result.outputText == "Rees\n")
    var compact = JSONCommand.QueryOptions()
    compact.layout = .compact
    #expect(try await JSONCommand.query("[.store.book[].price]", options: compact).run(on: store).get().outputText == "[8.95,12.99]\n")
    var status = JSONCommand.QueryOptions()
    status.exitStatus = true
    #expect(await JSONCommand.query(".missing", options: status).run(on: store).exitStatus == 1)
}

@Test func patchAndValidateReadTheirNamedFilesFromMemory() async throws {
    let patch = Array(#"[{"op":"replace","path":"/n","value":7}]"#.utf8)
    #expect(try await JSONCommand.patch(patch).run(on: #"{"n":1}"#).get().outputText == "{\n  \"n\": 7\n}\n")
    let schema = Array(#"{"type":"object","properties":{"n":{"$ref":"https://example.test/int"}}}"#.utf8)
    let resources = ["https://example.test/int": Array(#"{"type":"integer"}"#.utf8)]
    let valid = try await JSONCommand.validate(schema: schema, resources: resources).run(on: #"{"n":1}"#).get()
    #expect(valid.exitStatus == 0)
    #expect(try valid.values() == [try JSONParser().parse(#"{"valid":true,"issues":[],"truncated":false}"#)])
    let invalid = try await JSONCommand.validate(schema: schema, resources: resources, maxIssues: 10).run(on: #"{"n":"x"}"#).get()
    #expect(invalid.exitStatus == 1 && invalid.failure == nil)
    guard case .object(let verdict) = try invalid.values()[0] else { Issue.record("no verdict"); return }
    #expect(verdict["valid"] == .boolean(false))
    let unresolved = await JSONCommand.validate(schema: schema).run(on: "{}")
    #expect(unresolved.exitStatus == 5 && unresolved.failure?.code.hasPrefix("schemaCompilation.") == true)
}

@Test func schemaStreamAndRenderMatchTheCLI() async throws {
    let check = try await JSONCommand.schemaCheck().run(on: #"{"type":"string"}"#).get()
    guard case .object(let metadata) = try check.values()[0] else { Issue.record("no metadata"); return }
    #expect(metadata["completed"] == .boolean(true) && metadata["schemaKind"] == .string("object"))
    #expect(try await JSONCommand.stream(.cat).run(on: "1 {\"a\": [ 2 ]}\n").get().outputText == "1\n{\"a\":[2]}\n")
    #expect(try await JSONCommand.stream(.array).run(on: "[1, 2]").get().outputText == "1\n2\n")
    #expect(try await JSONCommand.stream(.check, framing: .ndjson).run(on: "1\n2\n").get().outputText == "{\"completed\":true,\"inputRecords\":2}\n")
    #expect(try await JSONCommand.render(.markdown).run(on: "[1]").get().outputText == "```json\n[\n\t1\n]\n```\n")
    let html = try await JSONCommand.render(.html(theme: .dark, title: "Doc")).run(on: "[1]").get()
    #expect(html.outputText.hasPrefix("<!doctype html>") && html.outputText.contains("Doc"))
}

@Test func parsedArgumentsRunLikeTheExecutable() async throws {
    let command = try JSONCommand.parse(arguments: ["format", "--compact", "--report=json"])
    let result = try await command.run(on: "[ 1 ]").get()
    #expect(result.outputText == "[1]\n")
    #expect(result.diagnosticsText.hasPrefix("{\"kind\":\"report\",\"version\":1,\"completed\":true,"))
    #expect(result.diagnosticsText.contains("\"limitsOrigin\":{\"profile\":\"balanced\""))
    #expect(try await command.run(on: "[1]", limits: .conservative).get().diagnosticsText.contains("\"profile\":\"conservative\""))
    let version = try await JSONCommand(arguments: ["--version"]).run(on: []).get()
    #expect(version.outputText.hasPrefix("swift-json "))
    let help = try await JSONCommand(arguments: ["help", "jsonpath"]).run(on: []).get()
    #expect(!help.output.isEmpty)
}

@Test func usageAndIOFailuresCarryTheCLIExitStatus() async throws {
    #expect(throws: JSONCommandFailure.self) { try JSONCommand.parse(arguments: ["frobnicate"]) }
    do { _ = try JSONCommand.parse(arguments: ["format", "--compact", "--tab"]) }
    catch { #expect(error.category == .usage && error.code == "conflictingIndentation" && error.exitStatus == 2) }
    let unknown = await JSONCommand(arguments: ["format", "--nope"]).run(on: "1")
    #expect(unknown.exitStatus == 2 && unknown.diagnosticsText == "swift-json: usage: unknownOption\n")
    let json = await JSONCommand(arguments: ["format", "--diagnostics=json"]).run(on: "[")
    #expect(json.exitStatus == 5 && json.diagnosticsText.hasPrefix("{\"kind\":\"diagnostic\",\"version\":1,\"category\":\"input\""))
    // Only the command's own named files exist; the file system is never read.
    let missing = await JSONCommand(arguments: ["format", "/etc/hostname"]).run(on: "1")
    #expect(missing.exitStatus == 7 && missing.failure?.code == "openInput")
}

@Test func outputDestinationsAreCapturedNotWritten() async throws {
    let result = try await JSONCommand(arguments: ["format", "--compact", "--output", "out.json"]).run(on: "[ 1 ]").get()
    #expect(result.output.isEmpty && result.files == ["out.json": Array("[1]\n".utf8)])
    let collision = await JSONCommand(arguments: ["patch", "--patch", "p.json", "--output", "p.json"], files: ["p.json": Array("[]".utf8)]).run(on: "1")
    #expect(collision.exitStatus == 7 && collision.failure?.code == "outputExists")
}

@Test func limitsProfilesBoundTheRun() async throws {
    let deep = String(repeating: "[", count: 5000) + String(repeating: "]", count: 5000)
    let result = await JSONCommand.format(.compact).run(on: deep, limits: .conservative)
    #expect(result.exitStatus == 6 && result.failure?.category == .resource && result.failure?.metric != nil)
}

@Test func cancellationEndsTheRunWithStatus130() async throws {
    let big = "[" + Array(repeating: "1", count: 200_000).joined(separator: ",") + "]"
    let task = Task { await JSONCommand.query("[.[] | . + 1] | length").run(on: big, limits: .offline) }
    task.cancel()
    let result = await task.value
    #expect(result.exitStatus == 130 && result.failure?.category == .cancelled)
}

@Test func shellCommandsAreQuotedForPOSIXShells() {
    #expect(JSONCommand.jsonPath("$.store.book[*]").shellCommand(file: "store.json") == "swift-json jsonpath -- '$.store.book[*]' store.json")
    #expect(JSONCommand.format(.compact).shellCommand() == "swift-json format --compact")
    #expect(JSONCommand.query("it's").shellCommand(file: "a b.json") == #"swift-json query -- 'it'\''s' 'a b.json'"#)
    #expect(JSONCommand.schemaCheck().shellCommand(file: "s.json") == "swift-json schema check s.json")
    #expect(JSONCommand.pointer("/a").allowingComments().arguments == ["pointer", "--jsonc", "--", "/a"])
}

@Test func diffWritesPatchesThatThePatchCommandApplies() async throws {
    let before = #"[{"id":1,"n":1},{"id":2},{"id":3}]"#, after = Array(#"[{"id":3},{"id":1,"n":2.50},{"id":2}]"#.utf8)
    let matched = try await JSONCommand.diff(to: after, as: .patch(matchKey: "id")).run(on: before).get()
    #expect(try matched.values() == [try JSONParser().parse(#"[{"op":"replace","path":"/0/n","value":2.50},{"op":"move","from":"/2","path":"/0"}]"#)])
    #expect(matched.outputText.contains("2.50"))
    for command in [JSONCommand.diff(to: after), .diff(to: after, as: .patch(matchKey: "id"))] {
        let patch = try await command.run(on: before).get()
        #expect(patch.exitStatus == 0)
        #expect(try await JSONCommand.patch(patch.output).run(on: before).get().values() == [try JSONParser().parse(after)])
    }
    #expect(try await JSONCommand.diff(to: Array("[ 1.0 ]".utf8)).run(on: "[1]").get().outputText == "[]\n")
    #expect(JSONCommand.diff(to: after, as: .patch(matchKey: "id")).shellCommand(file: "before.json") == "swift-json diff --match-key=id -- before.json after.json")
}

@Test func diffCheckReportsInequalityWithTheExitStatus() async throws {
    let formats: [JSONCommand.DiffFormat] = [.patch(), .patch(matchKey: "id"), .mergePatch]
    for format in formats {
        // Spelling and key order do not count; equal scalars are equal although their merge patch is not empty.
        for (before, after) in [(#"{"a":1.0,"b":[2]}"#, #"{"b":[2],"a":1}"#), ("[1]", "[1.0]"), ("null", "null")] {
            let equal = try await JSONCommand.diff(to: Array(after.utf8), as: format, check: true).run(on: before).get()
            #expect(equal.exitStatus == 0)
        }
        for (before, after) in [(#"{"a":1}"#, #"{"a":2}"#), (#"[{"id":1},{"id":2}]"#, #"[{"id":2},{"id":1}]"#), ("{}", "[]"), (#"{"é":1}"#, #"{"e\u0301":1}"#)] {
            let different = try await JSONCommand.diff(to: Array(after.utf8), as: format, check: true).run(on: before).get()
            let plain = try await JSONCommand.diff(to: Array(after.utf8), as: format).run(on: before).get()
            #expect(different.exitStatus == 1 && different.failure == nil)
            #expect(plain.exitStatus == 0 && plain.output == different.output)
        }
    }
    let malformed = await JSONCommand.diff(to: Array("{".utf8), check: true).run(on: "{}")
    #expect(malformed.exitStatus == 5)
}

@Test func mergePatchAppliesWhatDiffMergeWrites() async throws {
    let before = #"{"title":"a","author":{"given":"x","family":"y"},"n":2.50}"#, after = #"{"title":"b","author":{"given":"x"},"n":2.50,"tags":[null]}"#
    let patch = try await JSONCommand.diff(to: Array(after.utf8), as: .mergePatch).run(on: before).get()
    let result = try await JSONCommand.mergePatch(patch.output).run(on: before).get()
    #expect(try result.values() == [try JSONParser().parse(after)] && result.outputText.contains("2.50"))
    // A null patch replaces the document; it does not remove the root.
    #expect(try await JSONCommand.mergePatch(Array("null".utf8)).run(on: before).get().outputText == "null\n")
    let missing = await JSONCommand(arguments: ["patch", "--merge"]).run(on: "{}")
    #expect(missing.exitStatus == 2 && missing.failure?.code == "missingPatch")
}

@Test func diffMergeWritesMergePatchesAndRefusesNewNulls() async throws {
    let merge = JSONCommand.diff(to: Array(#"{"b":{"c":2},"d":[null]}"#.utf8), as: .mergePatch)
    #expect(try await merge.run(on: #"{"a":1,"b":{"c":1}}"#).get().values() == [try JSONParser().parse(#"{"a":null,"b":{"c":2},"d":[null]}"#)])
    let refused = await JSONCommand.diff(to: Array(#"{"a":null}"#.utf8), as: .mergePatch).run(on: "{}")
    #expect(refused.exitStatus == 5 && refused.output.isEmpty && refused.failure?.code == "unrepresentableNull")
    let commented = try await JSONCommand.diff(to: Array("{} // same".utf8), as: .mergePatch).allowingComments().run(on: "{}").get()
    #expect(commented.outputText == "{}\n")
    for (arguments, code) in [(["diff", "-"], "diffArity"), (["diff", "-", "-"], "repeatedStdin"), (["diff", "--merge", "--match-key", "id", "-", "b"], "conflictingDiffOptions")] {
        let failed = await JSONCommand(arguments: arguments).run(on: "{}")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code)
    }
}
