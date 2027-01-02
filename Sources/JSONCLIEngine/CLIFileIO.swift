// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFilterRuntime

/// A host input with the engine's accounting: every chunk is charged against
/// the invocation's work, retention and input quotas before it is used.
package final class CLIInput {
    private let source: any CLIByteSource
    package let path: String
    package init(path: String, host: any CLIHost) throws {
        self.path = path; source = try host.openInput(path)
    }
    package func next(context: inout CLIJobContext) throws -> [UInt8]? {
        try context.checkpoint()
        let capacity = min(UInt64(16384), context.limits.core[.chunkBytes])
        try context.require(.retainedBytes, context.used(.retainedBytes) + capacity)
        try context.meter.retain(capacity)
        defer { try? context.meter.release(capacity) }
        guard capacity > 0 else { throw CLIError(.resource, "limitExceeded", metric: "chunkBytes") }
        guard let chunk = try source.read(maximum: Int(capacity), context: &context), !chunk.isEmpty else { return nil }
        guard chunk.count <= Int(capacity) else { throw CLIError(.io, "readInput") }
        let count = UInt64(chunk.count)
        try context.charge(.totalInputBytes, count); try context.work(count)
        try context.meter.retain(count); try context.work(count)
        return chunk
    }
    package func document(interoperability: JSONInteroperability = .unrestricted, context: inout CLIJobContext) throws -> JSON {
        let retainedAtEntry = context.meter.used(.retainedBytes)
        let bytes = try contents(context: &context)
        try context.domain(.parsing)
        let value = try JSONParser(options: .init(syntax: context.syntax, interoperability: interoperability)).parse(bytes, meter: &context.meter)
        // Source bytes are dropped; parser-owned exact value state remains charged.
        try context.meter.release(UInt64(bytes.count))
        guard context.meter.used(.retainedBytes) >= retainedAtEntry else { throw CLIError(.usage, "invalidOwnership") }
        try context.charge(.totalRecords)
        return value
    }
    /// Every byte of the input. The bytes stay charged until the caller releases them.
    package func contents(context: inout CLIJobContext) throws -> [UInt8] {
        var bytes: [UInt8] = []
        while let chunk = try next(context: &context) {
            try context.meter.require(.inputBytes, UInt64(bytes.count) + UInt64(chunk.count))
            try context.work(UInt64(chunk.count)); try context.meter.retain(UInt64(chunk.count))
            bytes.append(contentsOf: chunk); try context.meter.release(UInt64(chunk.count))
        }
        return bytes
    }
}
/// A host output with the engine's accounting and commit semantics: results
/// written to standard output are committed as they are accepted, a named
/// destination only when ``finish(inputs:context:)`` installs it.
package final class CLIOutput {
    private let sink: any CLIByteSink
    private let destination: String?
    package init(destination: String?, overwrite: Bool, inputs: [String], host: any CLIHost, context: inout CLIJobContext) throws {
        self.destination = destination
        if let destination {
            try context.work(UInt64(destination.utf8.count)); try context.meter.retain(UInt64(destination.utf8.count) * 2 + 128)
        }
        sink = try host.openOutput(destination: destination, overwrite: overwrite, inputs: inputs)
    }
    package func write(_ bytes: [UInt8], context: inout CLIJobContext) throws {
        try context.charge(.totalOutputBytes, UInt64(bytes.count))
        if destination != nil { try context.charge(.diskStagingBytes, UInt64(bytes.count)) }
        try context.work(UInt64(bytes.count))
        try CLISinkTransfer.writeAll(count: bytes.count, context: &context) { range, context in
            try sink.write(bytes, range: range, context: &context)
        }
    }
    package func resultAccepted(context: inout CLIJobContext) {
        if destination == nil { context.committedResults = context.used(.totalResults) }
    }
    package func finish(inputs: [String], context: inout CLIJobContext) throws {
        try context.checkpoint()
        try sink.finish(inputs: inputs, context: &context)
        context.committedResults = context.used(.totalResults)
    }
}
