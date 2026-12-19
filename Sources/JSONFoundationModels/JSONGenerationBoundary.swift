// SPDX-License-Identifier: Apache-2.0
import JSON

/// The framework-independent half of the value bridge.
///
/// Foundation Models only exchanges JSON text, so both directions go through the
/// strict writer and parser. Export proves exactness by reading the framework's own
/// representation back and comparing it with the original value. The framework
/// callbacks are opaque: their work is outside the budget, never their results.
package enum JSONGenerationBoundary {
    /// Writes `value`, hands the text to `make`, reads the result back with `read`
    /// and requires the exact same JSON value.
    package static func export<Content>(_ value: JSON, limits: JSONLimits,
                                        make: (String) throws -> Content,
                                        read: (Content) throws -> String) throws -> Content {
        var meter = try JSONWorkMeter(limits: limits, domain: .writing)
        let bytes = try JSONWriter().write(value, meter: &meter)
        try meter.work(UInt64(bytes.count)); try meter.retain(UInt64(bytes.count))
        let text = String(decoding: bytes, as: UTF8.self)
        try meter.checkpoint()
        let content = try foreign { try make(text) }
        try meter.checkpoint()
        let exported = try read(content)
        let returned = try parse(exported, meter: &meter)
        guard try JSONComparison.equals(value, returned, meter: &meter) else {
            throw JSONGenerationFailure(.changedValue)
        }
        return content
    }

    /// Parses the completed JSON text that `read` returns.
    package static func importJSON(limits: JSONLimits, read: () throws -> String) throws -> JSON {
        var meter = try JSONWorkMeter(limits: limits, domain: .parsing)
        try meter.checkpoint()
        let text = try read()
        return try parse(text, meter: &meter)
    }

    /// Runs a framework callback; its own errors become ``JSONGenerationFailure/Reason/frameworkRejected``.
    package static func foreign<T>(_ body: () throws -> T) throws -> T {
        do { return try body() }
        catch let error as JSONFailure { throw error }
        catch let error as JSONGenerationFailure { throw error }
        catch is CancellationError { throw JSONFailure.cancelled }
        catch {
            try JSONFailure.checkCancellation()
            throw JSONGenerationFailure(.frameworkRejected)
        }
    }

    private static func parse(_ text: String, meter: inout JSONWorkMeter) throws -> JSON {
        try meter.operationDomain(.parsing)
        let count = UInt64(text.utf8.count)
        try meter.require(.inputBytes, count)
        try meter.work(count); try meter.retain(count)
        let result = try JSONParser().parse(Array(text.utf8), meter: &meter)
        try meter.operationDomain(.core)
        return result
    }
}
