// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
@testable import JSONFilterRuntime
@testable import JSONCLIEngine
@testable import JSONCLIHost

private func dxWaveDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cli-dxc05-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    return root
}

@Test func cliDXWaveJSONPathOccurrences() throws {
    let dir = try dxWaveDirectory(); defer { try? FileManager.default.removeItem(at: dir) }
    let input = dir.appendingPathComponent("in.json"), output = dir.appendingPathComponent("out.ndjson")
    try Data("[null,9007199254740993]".utf8).write(to: input)
    var context = try CLIJobContext()
    let args = try CLIArguments(["jsonpath", "$[1,0,1]", input.path, "--output", output.path], context: &context)
    #expect(try CLIEngine.execute(args, host: CLIProcessHost(), context: &context) == 0)
    let expected = "{\"path\":\"$[1]\",\"value\":9007199254740993}\n{\"path\":\"$[0]\",\"value\":null}\n{\"path\":\"$[1]\",\"value\":9007199254740993}\n"
    #expect(try Data(contentsOf: output) == Data(expected.utf8))
    #expect(context.used(.totalRecords) == 1 && context.committedResults == 3 && context.used(.totalResults) == 3)
    #expect(context.meter.statistics()[.compileWorkUnits] > 0 && context.meter.statistics()[.evaluationWorkUnits] > 0)
}

@Test func cliDXWaveJSONPathRejectsTailBeforeOutput() throws {
    let dir = try dxWaveDirectory(); defer { try? FileManager.default.removeItem(at: dir) }
    let input = dir.appendingPathComponent("in.json"), output = dir.appendingPathComponent("out.ndjson")
    try Data("[1,2] trailing".utf8).write(to: input); try Data("prior".utf8).write(to: output)
    var context = try CLIJobContext()
    let args = try CLIArguments(["jsonpath", "$[*]", input.path, "--output", output.path, "--overwrite"], context: &context)
    #expect(throws: JSONFailure.self) { _ = try CLIEngine.execute(args, host: CLIProcessHost(), context: &context) }
    #expect(context.used(.totalResults) == 0 && context.committedResults == 0)
    #expect(try Data(contentsOf: output) == Data("prior".utf8))
}

@Test func cliDXWaveJSONPathCompileBeforeOpenAndUsage() throws {
    var context = try CLIJobContext()
    let args = try CLIArguments(["jsonpath", "$[", "/not/opened"], context: &context)
    do { _ = try CLIEngine.execute(args, host: CLIProcessHost(), context: &context); Issue.record("Expected query syntax failure") }
    catch { #expect(CLIDiagnostics.classify(error).exit == 3) }
    #expect(context.used(.totalInputBytes) == 0)
    var usage = try CLIJobContext()
    #expect(throws: CLIError.self) { _ = try CLIArguments(["jsonpath", "$", "--raw-output"], context: &usage) }
    #expect(try CLIHelp.text(for: "jsonpath").contains("RFC 9535"))
}

@Test func cliDXWaveJSONPathCountAndWork() throws {
    let dir = try dxWaveDirectory(); defer { try? FileManager.default.removeItem(at: dir) }
    let input = dir.appendingPathComponent("in.json"), output = dir.appendingPathComponent("out.ndjson")
    try Data("[1,2,3]".utf8).write(to: input)
    var limits = CLILimits(); limits[.totalResults] = 2
    var context = try CLIJobContext(limits: limits)
    let args = try CLIArguments(["jsonpath", "$[*]", input.path, "--output", output.path], context: &context)
    do { _ = try CLIEngine.execute(args, host: CLIProcessHost(), context: &context); Issue.record("Expected result cap") }
    catch { #expect(CLIDiagnostics.classify(error).exit == 6) }
    #expect(!FileManager.default.fileExists(atPath: output.path) && context.committedResults == 0)
    limits = .init(); limits[.totalWorkUnits] = 1
    var work = try CLIJobContext(limits: limits)
    do { _ = try CLIEngine.execute(args, host: CLIProcessHost(), context: &work); Issue.record("Expected cumulative work cap") }
    catch { #expect(CLIDiagnostics.classify(error).exit == 6) }
}
