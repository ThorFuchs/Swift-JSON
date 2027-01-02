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

@Test func inspectShapeReportsRowsColumnsAndCoverage() async throws {
    let document = #"{"items":[{"id":1,"n":null},{"id":"b","tag":[]},[1,2],[],7]}"#
    let zero = #""object":0,"array":0,"string":0,"number":0,"boolean":0,"null":0"#
    let all = try await JSONCommand.inspectShape(at: "/items").run(on: document).get()
    #expect(try all.values() == [try JSONParser().parse("""
        {"version":1,"inspection":"shape","at":"/items","coverage":{"complete":true,"examinedRows":5,"totalRows":5},
         "rowKinds":{"object":2,"array":2,"string":0,"number":1,"boolean":0,"null":0},"arrayLengths":{"minimum":0,"maximum":2},
         "columns":[
          {"name":"id","firstRow":0,"present":2,"missing":0,"null":0,"kinds":{"object":0,"array":0,"string":1,"number":1,"boolean":0,"null":0}},
          {"name":"n","firstRow":0,"present":1,"missing":1,"null":1,"kinds":{"object":0,"array":0,"string":0,"number":0,"boolean":0,"null":1}},
          {"name":"tag","firstRow":1,"present":1,"missing":1,"null":0,"kinds":{"object":0,"array":1,"string":0,"number":0,"boolean":0,"null":0}}]}
        """)])
    let prefix = try await JSONCommand.inspectShape(at: "/items", maxRows: 1).run(on: document).get().values()[0].objectValue
    #expect(try prefix?["coverage"] == JSONParser().parse(#"{"complete":false,"examinedRows":1,"totalRows":5}"#))
    #expect(prefix?["columns"]?.arrayValue?.count == 2 && prefix?["arrayLengths"] == .null)
    let empty = try await JSONCommand.inspectShape(maxRows: 0).run(on: "[1]").get().values()[0].objectValue
    #expect(try empty?["rowKinds"] == JSONParser().parse("{\(zero)}") && empty?["columns"] == [])
}

@Test func inspectStructureListsNodesWithPointersThatResolve() async throws {
    // The key "/\u{301}" is one grapheme; its slash still needs escaping.
    let document = #"{"a/b":[1,{"~":null}],"/\u0301":true,"":"x"}"#
    let report = try await JSONCommand.inspectStructure().run(on: document).get().values()[0].objectValue
    let nodes = try #require(report?["nodes"]?.arrayValue).map { try #require($0.objectValue) }
    #expect(nodes.map { $0["path"] } == ["", "/a~1b", "/a~1b/0", "/a~1b/1", "/a~1b/1/~0", "/~1\u{301}", "/"])
    #expect(nodes.map { $0["kind"] } == ["object", "array", "number", "object", "null", "boolean", "string"])
    #expect(nodes.map { $0["depth"] } == [0, 1, 2, 2, 3, 1, 1])
    #expect(nodes.map { $0["children"] } == [3, 2, 0, 1, 0, 0, 0])
    #expect(try report?["coverage"] == JSONParser().parse(#"{"complete":true,"examinedNodes":7,"unexpandedNodes":0,"stoppedAtMaximum":false}"#))
    #expect(report?["maximumDepth"] == 3)
    for node in nodes {
        guard case .string(let path)? = node["path"] else { Issue.record("no path"); continue }
        #expect(try await JSONCommand.pointer(path).run(on: document).get().exitStatus == 0)
    }
}

@Test func inspectStructureStatesWhatItLeftOut() async throws {
    func report(_ command: JSONCommand) async throws -> JSONObject? { try await command.run(on: #"{"x":{"a":[1,2],"b":{}},"y":0}"#).get().values()[0].objectValue }
    let shallow = try await report(.inspectStructure(at: "/x", maxDepth: 1))
    #expect(shallow?["at"] == "/x" && shallow?["nodes"]?.arrayValue?.map { $0.objectValue?["path"] } == ["/x", "/x/a", "/x/b"])
    #expect(try shallow?["coverage"] == JSONParser().parse(#"{"complete":false,"examinedNodes":3,"unexpandedNodes":1,"stoppedAtMaximum":false}"#))
    let stopped = try await report(.inspectStructure(maxNodes: 2))
    #expect(try stopped?["coverage"] == JSONParser().parse(#"{"complete":false,"examinedNodes":2,"unexpandedNodes":0,"stoppedAtMaximum":true}"#))
    // Exactly as many nodes as allowed is complete.
    #expect(try await report(.inspectStructure(maxNodes: 7))?["coverage"]?.objectValue?["complete"] == true)
}

@Test func inspectFailsWithClassifiedErrors() async throws {
    let usage: [([String], String)] = [
        (["inspect"], "invalidInspectCommand"), (["inspect", "schema"], "invalidInspectCommand"), (["inspect", "shape", "-", "b"], "inputArity"),
        (["inspect", "shape", "--max-depth", "1"], "invalidInspectOption"), (["inspect", "structure", "--max-rows", "1"], "invalidInspectOption"),
        (["inspect", "shape", "--max-rows=-1"], "invalidInspectCount")]
    for (arguments, code) in usage {
        let failed = await JSONCommand(arguments: arguments).run(on: "[]")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code && failed.output.isEmpty)
    }
    let object = await JSONCommand.inspectShape().run(on: "{}")
    #expect(object.exitStatus == 5 && object.failure?.code == "wrongKind")
    let missing = await JSONCommand.inspectStructure(at: "/a").run(on: "{}")
    #expect(missing.exitStatus == 5 && missing.failure?.code == "missingTarget")
    // Inspection spends the invocation's one ledger, and its failure keeps the diagnostic.
    var limited = JSONCommand.inspectStructure()
    limited.arguments += ["--limits-file", "limits.json", "--diagnostics=json"]
    limited.files["limits.json"] = Array(#"{"version":1,"json":{"retainedBytes":60000}}"#.utf8)
    let small = await limited.run(on: "[1]"), large = await limited.run(on: "[" + Array(repeating: "1", count: 700).joined(separator: ",") + "]")
    #expect(small.exitStatus == 0)
    #expect(large.exitStatus == 6 && large.output.isEmpty && large.diagnosticsText.contains(#""category":"resource""#))
}

@Test func recordCommandsKeepTheSourceNumberSpellingOnRequest() async throws {
    let source = "[2.50, 0.1, 1E3, -0, {\"n\":1.0e+2}]"
    let preserved = "2.50\n0.1\n1E3\n-0\n{\"n\":1.0e+2}\n"
    #expect(try await JSONCommand.stream(.array, numberStyle: .preserved).run(on: source).get().outputText == preserved)
    #expect(try await JSONCommand.stream(.cat, numberStyle: .preserved).run(on: "2.50 0.1 1E3 -0 {\"n\":1.0e+2}").get().outputText == preserved)
    #expect(try await JSONCommand.stream(.cat, framing: .ndjson, numberStyle: .preserved).run(on: preserved).get().outputText == preserved)
    #expect(try await JSONCommand.jsonPath("$[0,2]", numberStyle: .preserved).run(on: source).get().outputText
        == "{\"path\":\"$[0]\",\"value\":2.50}\n{\"path\":\"$[2]\",\"value\":1E3}\n")
    // Without the option, and with the default spelled out, the output is the normalized one.
    for command in [JSONCommand.stream(.array), JSONCommand(arguments: ["stream", "array", "--number-style", "normalized"])] {
        #expect(try await command.run(on: "[2.50, 1E3, 100]").get().outputText == "2.5\n1000\n100\n")
    }
    #expect(JSONCommand.jsonPath("$", numberStyle: .preserved).allowingComments().arguments == ["jsonpath", "--number-style", "preserved", "--jsonc", "--", "$"])
    for (arguments, code) in [(["stream", "check", "--number-style", "preserved"], "checkNumberStyleConflict"), (["jsonpath", "$", "--number-style", "short"], "invalidNumberStyle")] {
        let failed = await JSONCommand(arguments: arguments).run(on: "1")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code)
    }
}

@Test func iJSONOptionRefusesValidInputOutsideTheProfile() async throws {
    let format = JSONCommand.format(.compact).requiringIJSON()
    #expect(try await format.run(on: "[2.50, \"é\"]").get().outputText == "[2.50,\"é\"]\n")
    for (input, code, offset) in [("[1, 9007199254740993]", "numberBeyondBinary64", UInt64(4)), ("{\"a\u{FFFE}\":1}", "noncharacter", 1)] {
        for command in [format, JSONCommand(arguments: ["validate"]).requiringIJSON(), .stream(.check).requiringIJSON(), .stream(.cat, framing: .ndjson).requiringIJSON()] {
            let refused = await command.run(on: input)
            #expect(refused.exitStatus == 5 && refused.failure?.code == code && refused.failure?.byteOffset == offset && refused.output.isEmpty)
        }
        #expect(await JSONCommand(arguments: ["validate"]).run(on: input).exitStatus == 0)
    }
    // Only the instance is held to the profile, never the schema.
    let schema = Array(#"{"maximum":9007199254740993}"#.utf8)
    #expect(try await JSONCommand.validate(schema: schema).requiringIJSON().run(on: "1").get().exitStatus == 0)
    #expect(await JSONCommand.pointer("/a").requiringIJSON().run(on: "{}").exitStatus == 2)
    #expect(JSONCommand(arguments: ["format", "--", "-x.json"]).requiringIJSON().arguments == ["format", "--i-json", "--", "-x.json"])
}

@Test func capabilitiesListEveryFactoryCommand() async throws {
    let report = try JSONParser().parse(try await JSONCommand.capabilities().run(on: []).get().outputText)
    let names = Set(try #require(try report.requiredMember("commands").arrayValue).compactMap { try $0.requiredMember("name").stringValue })
    let commands: [JSONCommand] = [.format(), .pointer(""), .jsonPath("$"), .query("."), .patch([]), .diff(to: []), .inspectShape(), .validate(schema: []),
                                   .schemaCheck(), .inferSchema(), .schemaExample(), .types(), .typesFromSchema(), .cborEncode(), .cborDecode(), .cborNotation(), .stream(.cat), .render(), .capabilities()]
    #expect(commands.allSatisfy { names.contains($0.name!) })
}

@Test func inferSchemaDescribesEveryRecord() async throws {
    let records = "{\"id\":1,\"tag\":\"a\"}\n{\"id\":2,\"tag\":\"a\"}\n"
    let schema = try await JSONCommand.inferSchema().run(on: records).get()
    #expect(schema.outputText == """
        {
          "$schema": "https://json-schema.org/draft/2020-12/schema",
          "type": "object",
          "properties": {
            "id": {
              "type": "integer"
            },
            "tag": {
              "type": "string"
            }
          },
          "required": [
            "id",
            "tag"
          ]
        }

        """)
    var options = JSONCommand.InferenceOptions()
    options.layout = .compact; options.framing = .ndjson; options.strict = true; options.enumLimit = 3
    options.formats = true; options.bounds = true; options.examples = 1; options.tuples = 2
    #expect(JSONCommand.inferSchema(options: options).shellCommand(file: "r.ndjson")
        == "swift-json schema infer --compact --framing ndjson --strict --formats --bounds --enum-limit=3 --examples=1 --tuples=2 r.ndjson")
    #expect(try await JSONCommand.inferSchema(options: options).run(on: records).get().outputText == """
        {"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","properties":{"id":{"type":"integer","minimum":1,"maximum":2,"examples":[1]},"tag":{"type":"string","enum":["a"]}},"required":["id","tag"],"additionalProperties":false}

        """)
    // The schema is the input `validate` takes.
    let verdict = try await JSONCommand.validate(schema: schema.output).run(on: #"{"id":3,"tag":"b"}"#).get()
    #expect(verdict.exitStatus == 0)
}

@Test func inferSchemaReadsSeveralFilesAndRefusesForeignOptions() async throws {
    let files: [String: [UInt8]] = ["a.json": Array(#"{"a":1}"#.utf8), "b.json": Array("// note\n{\"b\":2}".utf8)]
    let merged = await JSONCommand(arguments: ["schema", "infer", "--jsonc", "-c", "a.json", "b.json"], files: files).run(on: [])
    #expect(merged.outputText.contains(#""properties":{"a":{"type":"integer"},"b":{"type":"integer"}}}"#))
    let usage: [([String], String)] = [
        (["schema", "infer", "--enum-limit=-1"], "invalidInferenceCount"), (["schema", "infer", "--name", "x"], "invalidSchemaOption"),
        (["schema", "infer", "--resource", "https://a.test/=b.json"], "invalidSchemaOption"), (["schema", "check", "--strict", "-"], "invalidSchemaOption"),
        (["schema", "infer", "--framing", "array"], "invalidInputFraming"), (["schema", "infer", "-", "-"], "repeatedStdin"),
        (["schema", "infer", "--compact", "--tab"], "conflictingIndentation")]
    for (arguments, code) in usage {
        let failed = await JSONCommand(arguments: arguments).run(on: "{}")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code && failed.output.isEmpty, "\(arguments)")
    }
    // A record that is not JSON fails without a schema for the records before it.
    let broken = await JSONCommand.inferSchema().run(on: "{\"a\":1}\n{")
    #expect(broken.exitStatus == 5 && broken.output.isEmpty)
}

@Test func schemaExampleWritesAnAcceptedValue() async throws {
    let schema = Array(#"{"type":"object","properties":{"id":{"type":"integer","minimum":5},"mail":{"$ref":"https://a.test/mail"},"note":{"type":"string"}},"required":["id","mail"]}"#.utf8)
    let resources = ["https://a.test/mail": Array(#"{"type":"string","format":"email","minLength":3}"#.utf8)]
    let smallest = try await JSONCommand.schemaExample(resources: resources, layout: .compact).run(on: schema).get()
    #expect(smallest.outputText == #"{"id":5,"mail":"aaa"}"# + "\n")
    let command = JSONCommand.schemaExample(seed: .max, resources: resources, assertsFormats: true, provenance: true, layout: .compact)
    let first = try await command.run(on: schema).get()
    #expect(try await command.run(on: schema).get().output == first.output)
    let report = try JSONParser().parse(first.outputText)
    #expect(try report.requiredMember("valid").booleanValue == true && report.requiredMember("formatsAsserted").booleanValue == true)
    let provenance = try report.requiredMember("provenance")
    #expect(try provenance.requiredMember("seed").stringValue == "18446744073709551615")
    #expect(try provenance.requiredMember("profile").stringValue == "demonstration")
    let value = try report.requiredMember("value")
    let mail = try #require(try value.requiredMember("mail").stringValue)
    #expect(mail.contains("@"))
    let verdict = try await JSONCommand.validate(schema: schema, resources: resources).run(on: JSONWriter().writeString(value)).get()
    #expect(verdict.exitStatus == 0)
}

@Test func schemaExampleSaysWhyThereIsNoValue() async throws {
    let cases: [([String], String, Int32, String)] = [
        ([], "false", 5, "schemaExample.unsatisfiable"), ([], #"{"not":{}}"#, 5, "schemaExample.unsatisfiable"),
        ([], ##"{"$dynamicRef":"#x","$dynamicAnchor":"x"}"##, 5, "schemaExample.unsupportedFeature"),
        (["--max-attempts", "3"], #"{"type":"string","pattern":"^(a|b)+c$"}"#, 6, "schemaExample.searchExhausted"),
        ([], #"{"type":3}"#, 5, "schemaCompilation.schemaSyntax"), ([], #"{"$ref":"https://a.test/x"}"#, 5, "schemaCompilation.missingResource"),
        (["--seed", "-1"], "true", 2, "invalidSeed"), (["--seed", "18446744073709551616"], "true", 2, "invalidSeed"), (["--seed="], "true", 2, "invalidSeed"),
        (["--max-attempts", "0"], "true", 2, "invalidMaxAttempts"), (["--strict"], "true", 2, "invalidSchemaOption"),
        (["--name", "x"], "true", 2, "invalidSchemaOption"), (["a.json", "b.json"], "true", 2, "invalidSchemaCommand"),
        (["--resource", "https://a.test/x=-"], "true", 2, "repeatedStdin")]
    for (arguments, schema, status, code) in cases {
        let failed = await JSONCommand(arguments: ["schema", "example"] + arguments).run(on: schema)
        #expect(failed.exitStatus == status && failed.failure?.code == code && failed.output.isEmpty, "\(arguments) \(schema) \(failed.failure?.code ?? "")")
    }
    for form in ["check", "infer"] {
        let failed = await JSONCommand(arguments: ["schema", form, "--seed", "1", "-"]).run(on: "{}")
        #expect(failed.failure?.code == "invalidSchemaOption")
    }
}

@Test func typesWritesSwiftForDataAndSchemas() async throws {
    let records = "{\"id\":1,\"kind\":\"a\",\"at\":\"2026-12-25T00:00:00Z\"}\n{\"id\":2,\"kind\":\"a\",\"at\":\"2026-12-26T00:00:00Z\",\"price\":1.5}\n"
    #expect(try await JSONCommand.types().run(on: records).get().outputText == """
        // Generated by Swift-JSON from a JSON Schema.

        import Foundation

        struct Root: Codable, Hashable, Sendable {
            var id: Int
            var kind: String
            var at: String
            var price: Decimal?
        }

        """)
    var options = JSONCommand.TypesOptions()
    options.rootName = "Entry"; options.isPublic = true; options.numbers = .jsonNumber
    let command = JSONCommand.types(framing: .ndjson, enumLimit: 2, formats: true, options: options)
    #expect(command.shellCommand(file: "r.ndjson") == "swift-json types --root-name=Entry --public --numbers json-number --framing ndjson --enum-limit=2 --formats r.ndjson")
    let source = try await command.run(on: records).get().outputText
    for line in ["public struct Entry: Codable, Hashable, Sendable {", "    public var kind: Kind", "    public var at: Date", "    public var price: JSONNumber?", "    public enum Kind: String, Codable, Hashable, Sendable {"] {
        #expect(source.contains(line + "\n"), "\(line)")
    }
    // Inferring first and generating from the schema gives the same source.
    let schema = try await JSONCommand.inferSchema().run(on: records).get()
    #expect(try await JSONCommand.typesFromSchema().run(on: schema.output).get().output == JSONCommand.types().run(on: records).get().output)
}

@Test func typesRefusesWrongOptionsAndInput() async throws {
    let usage: [([String], String)] = [
        (["types", "--root-name", "class"], "invalidRootName"), (["types", "--root-name", "a b"], "invalidRootName"), (["types", "--numbers", "float"], "invalidNumberType"),
        (["types", "--from-schema", "--formats"], "invalidTypesOption"), (["types", "--from-schema", "--enum-limit", "2"], "invalidTypesOption"),
        (["types", "--from-schema", "--framing", "ndjson"], "invalidTypesOption"), (["types", "--from-schema", "a.json", "b.json"], "inputArity"),
        (["types", "-", "-"], "repeatedStdin"), (["types", "--framing", "array"], "invalidInputFraming")]
    for (arguments, code) in usage {
        let failed = await JSONCommand(arguments: arguments).run(on: "{}")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code && failed.output.isEmpty, "\(arguments)")
    }
    let broken = await JSONCommand.types().run(on: "{\"a\":1}\n{")
    #expect(broken.exitStatus == 5 && broken.output.isEmpty)
    let invalid = await JSONCommand.typesFromSchema().run(on: #"{"type":"text"}"#)
    #expect(invalid.exitStatus == 5 && invalid.failure?.code == "schemaCompilation.schemaSyntax" && invalid.output.isEmpty)
}

@Test func cborCommandsConvertBothWays() async throws {
    let document = #"{"b":[1,-2.5,0.1,null,true],"a":1234567890123456.78905}"#
    let encoded = try await JSONCommand.cborEncode().run(on: document).get().output
    #expect(encoded.prefix(4) == [0xA2, 0x61, 0x62, 0x85])
    #expect(try await JSONCommand.cborDecode(layout: .compact).run(on: encoded).get().outputText == document + "\n")
    let sorted = try await JSONCommand.cborEncode(deterministic: true).run(on: document).get().output
    #expect(try await JSONCommand.cborNotation().run(on: sorted).get().outputText == #"{"a": 4([-5, 2(h'06b14e9f812f366c39')]), "b": [1, -2.5, 0.1, null, true]}"# + "\n")
    #expect(try await JSONCommand.cborDecode(deterministic: true).run(on: sorted).get().output == JSONCommand.cborDecode().run(on: sorted).get().output)
    let refusals: [(JSONCommand, [UInt8], String)] = [
        (.cborDecode(deterministic: true), encoded, "nondeterministicCBOR"), (.cborEncode(numbers: .refusing), Array(document.utf8), "numberBeyondBinary64"),
        (.cborDecode(), [0x41, 0xFF], "unrepresentableBytes"), (.cborDecode(), [0x82, 0x01], "unexpectedEOF"), (.cborDecode(), [0x01, 0x01], "trailingData")]
    for (command, input, code) in refusals {
        let result = await command.run(on: input)
        #expect(result.exitStatus == 5 && result.failure?.code == code && result.output.isEmpty, "\(code): \(result.diagnosticsText)")
    }
    #expect(try await JSONCommand.cborEncode(numbers: .rounded).run(on: "0.12345678901234567890").get().output == [0xFB, 0x3F, 0xBF, 0x9A, 0xDD, 0x37, 0x46, 0xF6, 0x5F])
    let passkey: [UInt8] = [0xA2, 0x01, 0x02, 0x21, 0x41, 0xFF]
    #expect(try await JSONCommand.cborDecode(substitutes: true, layout: .compact).run(on: passkey).get().outputText == #"{"1":2,"-2":"_w"}"# + "\n")
    #expect(try await JSONCommand.cborEncode().allowingComments().run(on: "[1, /* two */ 2,]").get().output == [0x82, 1, 2])
    #expect(JSONCommand.cborEncode(deterministic: true, numbers: .rounded).shellCommand(file: "a.json") == "swift-json cbor encode --deterministic --numbers rounded a.json")
}

@Test func cborRefusesWrongOptions() async throws {
    let usage: [([String], String)] = [
        (["cbor"], "cborArity"), (["cbor", "read"], "cborArity"), (["cbor", "encode", "a", "b"], "cborArity"), (["cbor", "encode", "--substitute"], "invalidCBOROption"),
        (["cbor", "encode", "--compact"], "invalidCBOROption"), (["cbor", "decode", "--jsonc"], "invalidCBOROption"), (["cbor", "decode", "--numbers", "exact"], "invalidCBOROption"),
        (["cbor", "decode", "--notation", "--compact"], "invalidCBOROption"), (["cbor", "decode", "--notation", "--substitute"], "invalidCBOROption"), (["cbor", "encode", "--numbers", "float"], "invalidNumberPolicy")]
    for (arguments, code) in usage {
        let failed = await JSONCommand(arguments: arguments).run(on: "{}")
        #expect(failed.exitStatus == 2 && failed.failure?.code == code && failed.output.isEmpty, "\(arguments)")
    }
}
