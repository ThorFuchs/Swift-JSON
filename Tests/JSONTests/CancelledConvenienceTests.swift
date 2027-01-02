// SPDX-License-Identifier: Apache-2.0
import JSON
import Testing

/// Conveniences that cannot throw must not depend on whether their task is cancelled.
@Suite struct CancelledConvenienceTests {
    /// Runs `body` in a task that is already cancelled when it starts.
    private func cancelled<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try body()
        }
        task.cancel()
        return try await task.value
    }

    @Test func literalsKeepTheirValue() async throws {
        let value = try await cancelled { () -> JSON in ["name": "Ada", "tags": ["math", 15], "none": nil] }
        #expect(value.description == #"{"name":"Ada","tags":["math",15],"none":null}"#)
        let object = try await cancelled { () -> JSONObject in ["a": 1] }
        #expect(object.count == 1)
        let pointer = try await cancelled { () -> JSONPointer in "/items/0/a~1b" }
        #expect(pointer.tokens.map(\.string) == ["items", "0", "a/b"])
    }

    @Test func readsAndTextKeepTheirValue() async throws {
        // 40 digits take the general conversion through text, which has its own checkpoints.
        let long = "0.1234567890123456789012345678901234567891"
        let value = try JSONParser().parse(#"{"int":42,"double":0.1,"long":\#(long),"list":[7]}"#)
        #expect(try await cancelled { value["int"]?.intValue } == 42)
        #expect(try await cancelled { value["double"]?.doubleValue } == 0.1)
        #expect(try await cancelled { value["long"]?.doubleValue } == 0.12345678901234568)
        #expect(try await cancelled { value[pointer: "/list/0"]?.intValue } == 7)
        #expect(try await cancelled { value.description } == #"{"int":42,"double":0.1,"long":\#(long),"list":[7]}"#)
        #expect(try await cancelled { value["long"]?.numberValue?.description } == long)
    }

    /// Work beyond one cancellation quantum reaches the periodic checks as well.
    @Test func largeValuesKeepTheirText() async throws {
        let text = String(repeating: "x", count: 300_000)
        let value = JSON.array([.string(text)])
        #expect(try await cancelled { value.description.utf8.count } == 300_004)
    }

    @Test func throwingOperationsStillReportCancellation() async throws {
        let value: JSON = ["a": 1]
        let operations: [@Sendable () throws -> Void] = [
            { _ = try JSONParser().parse("{}") },
            { _ = try JSONWriter().writeString(value) },
            { _ = try JSONPointer(parsing: "/a") },
            { _ = try value["a"]?.numberValue?.integer(as: Int.self) },
        ]
        for operation in operations {
            do {
                try await cancelled(operation)
                Issue.record("a cancelled operation returned")
            } catch let failure as JSONFailure { #expect(failure.code == .cancelled) }
        }
    }
}
