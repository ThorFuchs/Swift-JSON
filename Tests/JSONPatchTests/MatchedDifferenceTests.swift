// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONPatch

private func parse(_ text: String) throws -> JSON { try JSONParser().parse(text) }
private func pointer(_ text: String) throws -> JSONPointer { try JSONPointer(parsing: text) }

/// Applies the `id`-matched difference and returns the operations, recording any mismatch.
@discardableResult
private func roundTrip(_ source: JSON, _ target: JSON, sourceLocation: SourceLocation = #_sourceLocation) throws -> [JSONPatchOperation] {
    let patch = try JSONPatch.difference(from: source, to: target, matching: .key("id"))
    #expect(try patch.applying(to: source) == .document(target), sourceLocation: sourceLocation)
    return patch.operations
}
private func records(_ identifiers: [Int]) throws -> JSON {
    .array(try identifiers.map { .object(try JSONObject(members: [JSONMember("id", value: .number(JSONNumber(integer: $0)))])) })
}
private func isMove(_ operation: JSONPatchOperation) -> Bool { if case .move = operation { true } else { false } }

@Test func matchedDifferenceMovesRecordsInsteadOfReplacingThem() throws {
    let source = try parse(#"[{"id":"a","n":1},{"id":"b","n":2},{"id":"c","n":3}]"#)
    let target = try parse(#"[{"id":"c","n":3},{"id":"a","n":1},{"id":"b","n":2}]"#)
    #expect(try roundTrip(source, target) == [.move(from: pointer("/2"), path: pointer("/0"))])
    // Positional matching stays the default and needs an operation per member.
    #expect(try JSONPatch.difference(from: source, to: target).operations.count == 6)
    #expect(try JSONPatch.difference(from: source, to: target, matching: .position).operations
            == JSONPatch.difference(from: source, to: target).operations)
    #expect(try roundTrip(source, source).isEmpty)
}

@Test func matchedDifferenceEditsRemovesMovesAndAddsInOrder() throws {
    let source = try parse(#"{"rows":[{"id":1,"v":"x"},{"id":2},{"id":3},{"id":4}]}"#)
    let target = try parse(#"{"rows":[{"id":9},{"id":4},{"id":1.0,"v":"y"},{"id":3}]}"#)
    #expect(try roundTrip(source, target) == [
        .replace(path: pointer("/rows/0/v"), value: "y"),
        .remove(path: pointer("/rows/1")),
        .move(from: pointer("/rows/2"), path: pointer("/rows/0")),
        .add(path: pointer("/rows/0"), value: parse(#"{"id":9}"#)),
    ])
    // Records nested in a moved record are matched too, before anything moves.
    #expect(try roundTrip(parse(#"[{"id":1},{"id":2,"sub":[{"id":"a"},{"id":"b"}]}]"#),
                          parse(#"[{"id":2,"sub":[{"id":"b"},{"id":"a"}]},{"id":1}]"#)) == [
        .move(from: pointer("/1/sub/0"), path: pointer("/1/sub/1")), .move(from: pointer("/0"), path: pointer("/1")),
    ])
}

@Test func matchedDifferenceFallsBackToPositionWithoutUniqueKeys() throws {
    for (source, target) in [
        (#"[{"id":1},{"id":2}]"#, #"[{"id":2},{"id":1},{"id":1}]"#),   // duplicate in the target
        (#"[{"id":1},{"id":1.0}]"#, #"[{"id":2},{"id":1}]"#),           // equal decimals are duplicates
        (#"[{"id":1},{"x":2}]"#, #"[{"x":2},{"id":1}]"#),               // missing key
        (#"[{"id":null},{"id":2}]"#, #"[{"id":2},{"id":null}]"#),       // not a string or number
        (#"[{"id":1},7]"#, #"[7,{"id":1}]"#),                           // not an object
    ] {
        let operations = try roundTrip(parse(source), parse(target))
        #expect(!operations.contains(where: isMove))
        #expect(try operations == JSONPatch.difference(from: parse(source), to: parse(target)).operations)
    }
    // Strings and numbers, and canonically equivalent strings, are different identifiers.
    #expect(try roundTrip(parse(#"[{"id":1},{"id":"1"}]"#), parse(#"[{"id":"1"},{"id":1}]"#)).count == 1)
    #expect(try roundTrip(parse("[{\"id\":\"\u{e9}\"},{\"id\":\"e\u{301}\"}]"), parse("[{\"id\":\"e\u{301}\"},{\"id\":\"\u{e9}\"}]")).count == 1)
    #expect(try roundTrip(parse("[]"), parse(#"[{"id":1},{"id":2}]"#)).count == 2)
    #expect(try roundTrip(parse(#"[{"id":1},{"id":2}]"#), parse("[]")).count == 2)
}

@Test func matchedDifferenceUsesTheFewestMovesForEveryPermutation() throws {
    /// Length of the longest increasing subsequence, by exhaustive extension.
    func longest(_ values: [Int]) -> Int {
        var best = [Int]()
        for (index, value) in values.enumerated() { best.append(1 + (values.indices.prefix(index).filter { values[$0] < value }.map { best[$0] }.max() ?? 0)) }
        return best.max() ?? 0
    }
    func permutations(_ values: [Int]) -> [[Int]] {
        values.isEmpty ? [[]] : values.flatMap { head in permutations(values.filter { $0 != head }).map { [head] + $0 } }
    }
    let source = try records(Array(0..<6))
    for order in permutations(Array(0..<6)) {
        let operations = try roundTrip(source, records(order))
        #expect(operations.allSatisfy(isMove) && operations.count == 6 - longest(order))
    }
}

@Test func matchedDifferenceAppliesToTargetOnAGeneratedCorpus() throws {
    var state: UInt64 = 0x5eed_204
    func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    func table(_ depth: Int) throws -> JSON {
        var identifiers = Array(0..<12)
        for index in identifiers.indices { identifiers.swapAt(index, next(12)) }
        return .array(try identifiers.prefix(next(13)).map { identifier in
            var members = [JSONMember("id", value: identifier % 3 == 0 ? .string("r\(identifier)") : .number(JSONNumber(integer: identifier)))]
            if next(2) == 0 { members.append(JSONMember("v", value: .number(JSONNumber(integer: next(3))))) }
            if depth < 2, next(3) == 0 { members.append(JSONMember("rows", value: try table(depth + 1))) }
            return .object(try JSONObject(members: members))
        })
    }
    var moves = 0
    for _ in 0..<300 { moves += try roundTrip(table(0), table(0)).filter(isMove).count }
    #expect(moves > 300)
}

@Test func matchedDifferenceIsBoundedReportedAndScales() async throws {
    let source = try records([1, 2, 3]), target = try records([3, 2, 1])
    var statistics = JSONOperationStatistics()
    #expect(try JSONPatch.difference(from: source, to: target, matching: .key("id"), statistics: &statistics).operations.count == 2)
    #expect(statistics.domain == .patch && statistics[.workUnits] > 0)
    var limits = JSONLimits.balanced; limits[.operations] = 1
    do { _ = try JSONPatch.difference(from: source, to: target, matching: .key("id"), options: .init(limits: limits)); Issue.record("Expected an operation limit failure") }
    catch let failure { #expect(failure.resource?.metric == .operations) }
    limits = .balanced; limits[.workUnits] = 40
    do { _ = try JSONPatch.difference(from: source, to: target, matching: .key("id"), options: .init(limits: limits)); Issue.record("Expected a work limit failure") }
    catch let failure { #expect(failure.category == .resource) }

    // Moving one record of a long list costs work proportional to the list, not its square.
    func work(_ count: Int) throws -> UInt64 {
        var statistics = JSONOperationStatistics()
        let patch = try JSONPatch.difference(from: records(Array(0..<count)), to: records([count - 1] + Array(0..<(count - 1))), matching: .key("id"), statistics: &statistics)
        #expect(patch.operations.count == 1)
        return statistics[.workUnits]
    }
    #expect(try work(4000) < 6 * work(1000))

    let task = Task {
        while !Task.isCancelled { await Task.yield() }
        _ = try JSONPatch.difference(from: source, to: target, matching: .key("id"))
    }
    task.cancel()
    do { try await task.value; Issue.record("Cancelled difference must throw") }
    catch { #expect(error.isJSONCancellation) }
}
