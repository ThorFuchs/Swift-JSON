// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Synchronization
import Testing

@Test func pathActiveNestedEvaluationCancellationCannotPublish() async throws {
    let plan = try JSONPathCompiler.compile("$[?count(@.children[?!search(@,'z')]) == 128]").result
    let children = JSON.array(Array(repeating: .string("abcdefghijk"), count: 128))
    let root = JSON.object(try JSONObject(members: [.init("children", value: children)]))
    let input = JSON.array([root, root])
    let complete = try JSONPathEvaluator.evaluate(input, using: plan, limits: .offline)
    #expect(complete.result.map(\.normalizedPath) == ["$[0]", "$[1]"])
    let progress = Mutex((first: Optional<UInt64>.none, last: UInt64(0)))
    let cancelled = Task.detached {
        try JSONPathEvaluator.evaluate(input, using: plan, limits: .offline,
                                      evaluationCheckpointObserver: { work in
            let reached = progress.withLock { state in
                if state.first == nil { state.first = work }
                state.last = work
                return work - (state.first ?? work) >= 2048
            }
            if reached { withUnsafeCurrentTask { $0?.cancel() } }
        })
    }
    await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
    let observed = progress.withLock { $0 }
    let first = try #require(observed.first)
    #expect(observed.last - first >= 2048)
    #expect(observed.last < complete.statistics[.workUnits])
    #expect(try JSONPathEvaluator.evaluate(input, using: plan, limits: .offline).statistics == complete.statistics)
}
