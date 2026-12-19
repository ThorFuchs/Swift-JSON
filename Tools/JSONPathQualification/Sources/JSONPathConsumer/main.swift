// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONPath

private func sendable<T: Sendable>(_ value: T) {}
private func passed(_ id: String) { print("JSONPATH_PUBLIC_CHECK \(id) passed") }

let compiler = JSONPathCompiler()
let evaluator = JSONPathEvaluator()
let root = try JSONParser().parse(#"{"limit":9007199254740992,"items":[{"n":9007199254740993,"name":"Luna"},{"n":9007199254740992,"name":"Bella"},{"n":9007199254740994,"name":"Amigo"}]}"#)
let query = "$.items[?@.n > $.limit && match(@.name,'[A-Za-z]+')].n"
let compiled = try JSONOperationReport.collecting { statistics in try compiler.compile(query, statistics: &statistics) }
let report = try JSONOperationReport.collecting { statistics in try evaluator.evaluate(root, using: compiled.result, statistics: &statistics) }
sendable(compiler); sendable(evaluator); sendable(compiled); sendable(report)
precondition(compiler.limits == .balanced && evaluator.limits == .balanced)
precondition(report.result.map(\.normalizedPath) == ["$['items'][0]['n']", "$['items'][2]['n']"])
let numbers = try report.result.map { try $0.value.numberValue!.integer(as: Int64.self) }
precondition(numbers == [9007199254740993, 9007199254740994])
precondition(report.result[0].location == [.key("items"), .index(0), .key("n")])
passed("exact")

let duplicates = try evaluator.evaluate(root, using: compiler.compile("$.items[0,0].name"))
precondition(duplicates.count == 2 && duplicates.allSatisfy { $0.value == .string("Luna") })
precondition(duplicates[0].location == duplicates[1].location)
precondition(duplicates[0].normalizedPath == "$['items'][0]['name']")
passed("occurrences")

let presence = try JSONParser().parse(#"{"0":null,"é":1,"e\u0301":2}"#)
let matches = try evaluator.evaluate(presence, using: compiler.compile("$.*"))
precondition(matches.count == 3 && matches[0].location == [.key("0")] && matches[0].value == .null)
precondition(matches[1].location != matches[2].location)
for match in matches {
    let one = try evaluator.evaluate(presence, using: compiler.compile(match.normalizedPath))
    precondition(one.count == 1 && one[0].location == match.location && one[0].value == match.value)
}
let missing = try evaluator.evaluate(presence, using: compiler.compile("$.missing"))
precondition(missing.isEmpty)
passed("locations")

precondition(compiled.statistics[.compileWorkUnits] > 0)
precondition(report.statistics[.evaluationWorkUnits] > 0 && report.statistics[.regexCompileWorkUnits] > 0)
precondition(report.statistics[.outputBytes] == UInt64(report.result.reduce(0) { $0 + $1.normalizedPath.utf8.count }))
let simple = try evaluator.evaluate(root, using: compiler.compile(query))
precondition(simple.map(\.normalizedPath) == report.result.map(\.normalizedPath))
passed("reports")

let badQueries: [(String, JSONPathCompilationFailure.Reason)] = [("$[", .invalidSyntax), ("$[?@ == 01]", .invalidSyntax), ("$[9007199254740992]", .integerOutOfRange), ("$[?" + String(repeating: "(", count: 32) + "@" + String(repeating: ")", count: 32) + "]", .nestingLimit)]
for (bad, expected) in badQueries {
    do { _ = try compiler.compile(bad); fatalError("bad query accepted") }
    catch let failure as JSONPathCompilationFailure {
        precondition(failure.reason == expected && failure.byteOffset <= UInt64(bad.utf8.count))
        if bad == "$[?@ == 01]" { precondition(failure.byteOffset == 8) }
    }
}
passed("typed-errors")

var small = JSONLimits.balanced; small[.inputBytes] = 0
do { _ = try JSONPathCompiler(limits: small).compile("$"); fatalError("compile quota ignored") }
catch let error as JSONFailure { precondition(error.resource?.metric == .inputBytes) }
small = .balanced; small[.compiledPlanBytes] = 0
do { _ = try JSONPathEvaluator(limits: small).evaluate(root, using: compiled.result); fatalError("plan re-admission ignored") }
catch let error as JSONFailure { precondition(error.resource?.metric == .compiledPlanBytes) }
small = .balanced; small[.outputBytes] = report.statistics[.outputBytes] - 1
do { _ = try JSONPathEvaluator(limits: small).evaluate(root, using: compiled.result); fatalError("output quota ignored") }
catch let error as JSONFailure { precondition(error.resource?.metric == .outputBytes) }
small = .balanced; small[.cancellationQuantum] = 0
do { _ = try JSONPathCompiler(limits: small).compile("$"); fatalError("invalid limits accepted") }
catch let error as JSONFailure { precondition(error.category == .configuration && error.code == .invalidLimits) }
passed("limits")

let cancelled = Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    return try evaluator.evaluate(root, using: compiled.result)
}
do { _ = try await cancelled.value; fatalError("cancelled call returned") }
catch let cancellation as JSONFailure where cancellation.isCancellation {}
passed("cancellation")

try await withThrowingTaskGroup(of: [String].self) { group in
    for _ in 0..<4 {
        group.addTask { try evaluator.evaluate(root, using: compiled.result).map(\.normalizedPath) }
    }
    for try await paths in group { precondition(paths == report.result.map(\.normalizedPath)) }
}
passed("concurrent-reuse")
print("JSONPATH_PUBLIC_CONSUMER passed cases=8")
