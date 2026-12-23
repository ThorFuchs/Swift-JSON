// SPDX-License-Identifier: Apache-2.0
import Testing
import JSON
import JSONPatch
private func parse(_ text: String) throws -> JSON { try JSONParser().parse(text) }
@Test func mergePatchRFC7396ExamplesAndScalarKeys() throws {
    let target = try parse(#"{"title":"Goodbye!","author":{"givenName":"John","familyName":"Doe"},"tags":["example","sample"],"content":"unchanged"}"#)
    let changes = try parse(#"{"title":"Hello!","phoneNumber":"+01-123-456-7890","author":{"familyName":null},"tags":["example"]}"#)
    #expect(try JSONMergePatch(changes).applying(to: target) == parse(#"{"title":"Hello!","author":{"givenName":"John"},"tags":["example"],"content":"unchanged","phoneNumber":"+01-123-456-7890"}"#))
    #expect(try JSONMergePatch(.null).applying(to: target) == .null)
    #expect(try JSONMergePatch(parse(#"{"a":{"b":null,"c":3}}"#)).applying(to: .array([])) == parse(#"{"a":{"c":3}}"#))
    let distinct = try parse(#"{"é":1,"é":2}"#)
    #expect(try JSONMergePatch(parse(#"{"é":null}"#)).applying(to: distinct) == parse(#"{"é":2}"#))
}

@Test func mergePatchAdmitsInputsIndividuallyAndChecksIntermediateStates() throws {
    let input = try parse(#"{"drop":[1,2,3],"keep":0}"#)
    var limits = JSONLimits.balanced; limits[.nodes] = 6
    #expect(try JSONMergePatch(parse(#"{"keep":1}"#)).applying(to: input,options: .init(limits: limits)) == parse(#"{"drop":[1,2,3],"keep":1}"#))
    // Both inputs fit separately and the final result fits, but the first stage does not.
    let patch = try parse(#"{"grow":[4,5,6],"drop":null}"#)
    #expect(throws: JSONFailure.self) { try JSONMergePatch(patch).applying(to: input,options: .init(limits: limits)) }
    #expect(input == (try parse(#"{"drop":[1,2,3],"keep":0}"#)))
}

/// Applies the generated merge patch and returns it, recording any mismatch.
@discardableResult
private func mergeRoundTrip(_ source: JSON, _ target: JSON, sourceLocation: SourceLocation = #_sourceLocation) throws -> JSON {
    let patch = try JSONMergePatch.difference(from: source, to: target)
    #expect(try patch.applying(to: source) == target, sourceLocation: sourceLocation)
    return patch.patch
}

@Test func mergeDifferenceHoldsOnlyWhatChanged() throws {
    let source = try parse(#"{"title":"Goodbye!","author":{"givenName":"John","familyName":"Doe"},"tags":["example","sample"],"content":"unchanged","n":1.0}"#)
    let target = try parse(#"{"n":1,"title":"Hello!","author":{"givenName":"John"},"tags":["example"],"content":"unchanged","phone":"+01"}"#)
    let patch = try mergeRoundTrip(source, target)
    #expect(try JSONWriter().writeString(patch) == #"{"title":"Hello!","author":{"familyName":null},"tags":["example"],"phone":"+01"}"#)
    #expect(try mergeRoundTrip(source, source) == parse("{}"))
    // Canonically equivalent keys are different members.
    #expect(try mergeRoundTrip(parse("{\"\u{e9}\":1}"), parse("{\"e\u{301}\":1}")) == parse("{\"\u{e9}\":null,\"e\u{301}\":1}"))
    // More members than an object keeps without a hash index.
    let wide = JSON.object(try JSONObject(members: (0..<100).map { JSONMember(JSONKey("k\($0)"), value: .number(JSONNumber(integer: $0))) }))
    #expect(try mergeRoundTrip(wide, parse(#"{"k99":99,"k5":6}"#)).objectValue?.count == 99)
}

@Test func mergeDifferenceReplacesOtherKindsWhole() throws {
    for (source, target, patch) in [
        ("[1,2]", "[1,2]", "[1,2]"), ("{}", "null", "null"), (#"{"a":1}"#, "7", "7"),
        ("[1]", "{}", "{}"), ("3", #"{"a":{}}"#, #"{"a":{}}"#),
        (#"{"a":1}"#, #"{"a":{}}"#, #"{"a":{}}"#), (#"{"a":{}}"#, #"{"a":{},"b":{}}"#, #"{"b":{}}"#),
        (#"{"a":{"b":1}}"#, #"{"a":[{"b":null},null]}"#, #"{"a":[{"b":null},null]}"#),
        (#"{"a":{"b":{"c":1}}}"#, #"{"a":{"b":{}}}"#, #"{"a":{"b":{"c":null}}}"#),
        (#"{"a":null,"b":1}"#, #"{"a":null,"b":2}"#, #"{"b":2}"#),
        (#"{"a":{"x":null}}"#, #"{"a":{"x":null,"y":1}}"#, #"{"a":{"y":1}}"#),
    ] { #expect(try mergeRoundTrip(parse(source), parse(target)) == parse(patch)) }
}

@Test func mergeDifferenceRefusesNullMembersItCannotSet() throws {
    for (source, target) in [
        ("{}", #"{"a":null}"#), (#"{"a":1}"#, #"{"a":null}"#), (#"{"a":{"b":1}}"#, #"{"a":{"b":null}}"#),
        ("[]", #"{"a":{"b":null}}"#), (#"{"a":[]}"#, #"{"a":{"b":null}}"#), ("{}", #"{"a":{"b":{"c":null}}}"#),
        // The source itself is not an object, so even its equal-looking null is new.
        ("null", #"{"a":null}"#),
    ] {
        do { _ = try JSONMergePatch.difference(from: parse(source), to: parse(target)); Issue.record("Expected a refusal for \(target)") }
        catch let failure as JSONFailure { #expect(failure.category == .patch && failure.code == .unrepresentableNull) }
    }
}

@Test func mergeDifferenceAppliesToTargetOnAGeneratedCorpus() throws {
    var state: UInt64 = 0x5eed_167
    func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
    func value(_ depth: Int, nullMembers: Bool) throws -> JSON {
        switch next(depth > 3 ? 3 : 7) {
        case 0: return .boolean(next(2) == 0)
        case 1: return .number(try JSONNumber(parsing: ["0", "1", "1.0", "3e2"][next(4)]))
        case 2: return .string(["", "a", "\u{e9}", "e\u{301}"][next(4)])
        case 3: return .array(try (0..<next(3)).map { _ in next(3) == 0 ? .null : try value(depth + 1, nullMembers: true) })
        default:
            var members: [JSONMember] = []
            for key: JSONKey in ["a", "b", "c", "d/e"] where next(3) > 0 {
                members.append(.init(key, value: nullMembers && next(5) == 0 ? .null : try value(depth + 1, nullMembers: nullMembers)))
            }
            return .object(try JSONObject(members: members))
        }
    }
    /// The oracle: whether a null member of `target` is absent from `source`.
    func needsNull(_ source: JSON?, _ target: JSON) -> Bool {
        guard case .object(let object) = target else { return false }
        return object.contains { member in
            let old = source?.objectValue?[member.key.string]
            return member.value.isNull ? old != .null : needsNull(old, member.value)
        }
    }
    var refused = 0, patched = 0
    for index in 0..<800 {
        let nulls = index % 2 == 0
        let source = try value(0, nullMembers: nulls), target = try value(0, nullMembers: nulls)
        if needsNull(source, target) {
            refused += 1
            #expect(throws: JSONFailure.self) { try JSONMergePatch.difference(from: source, to: target) }
        } else { patched += 1; try mergeRoundTrip(source, target) }
        try mergeRoundTrip(source, source)
    }
    #expect(refused > 50 && patched > 500)
}

@Test func mergeDifferenceIsBoundedReportedAndCancellable() async throws {
    let source = try parse(#"{"a":1,"b":{"c":2}}"#), target = try parse(#"{"b":{"c":3},"d":4}"#)
    var statistics = JSONOperationStatistics()
    #expect(try JSONMergePatch.difference(from: source, to: target, statistics: &statistics).patch == parse(#"{"a":null,"b":{"c":3},"d":4}"#))
    #expect(statistics.domain == .patch && statistics[.workUnits] > 0)
    var limits = JSONLimits.balanced; limits[.workUnits] = 20
    do { _ = try JSONMergePatch.difference(from: source, to: target, options: .init(limits: limits)); Issue.record("Expected a work limit failure") }
    catch let failure { #expect(failure.category == .resource) }
    // Each input fits; the patch with its null members does not.
    limits = .balanced; limits[.nodes] = 3
    #expect(throws: JSONFailure.self) { try JSONMergePatch.difference(from: parse(#"{"a":1,"b":2}"#), to: parse(#"{"c":1,"d":2}"#), options: .init(limits: limits)) }
    let task = Task {
        while !Task.isCancelled { await Task.yield() }
        _ = try JSONMergePatch.difference(from: source, to: target)
    }
    task.cancel()
    do { try await task.value; Issue.record("Cancelled difference must throw") }
    catch { #expect(error.isJSONCancellation) }
}
