// SPDX-License-Identifier: Apache-2.0
import Benchmark
import Foundation
import IkigaJSON
import JSON
import YYJSON

// Benchmark names follow "<operation>.<fixture>.<library>" so results group by workload.
// BENCHMARK_MODE=counts (default): malloc calls only; deterministic enough for PR gates
// (instruction counts vary on shared runners and their collection adds mallocs).
// BENCHMARK_MODE=time: wall clock + throughput; informative only, never gated on shared runners.
// BENCHMARK_MODE=profile-memory or profile-time: paired Codable diagnostics,
// including a workload whose native boxes have no keyed members. Never used by the count gate.

private struct Library: Sendable {
    let id: String
    let encode: @Sendable (any Encodable) throws -> Data
    let decode: @Sendable (any Decodable.Type, Data) throws -> any Decodable
    let parseTree: @Sendable (Data) throws -> Any
}

// The default `.balanced` profile rejects the 10k-point geometry (numeric work budget);
// `.offline` admits every fixture. Budget accounting stays on, as in production use.
private let swiftJSONParser = JSONParser(options: .init(limits: .offline))
private let swiftJSONWriter = JSONWriter(options: .init(limits: .offline))
private let swiftJSONCoding = JSONCodingOptions(limits: .offline)

private let libraries: [Library] = [
    Library(id: "foundation",
            encode: { try Foundation.JSONEncoder().encode($0) },
            decode: { try Foundation.JSONDecoder().decode($0, from: $1) },
            parseTree: { try JSONSerialization.jsonObject(with: $0) }),
    Library(id: "swiftjson",
            encode: { try swiftJSONWriter.encode($0, coding: swiftJSONCoding) },
            decode: { try swiftJSONParser.decode($0, from: $1, coding: swiftJSONCoding) },
            parseTree: { try swiftJSONParser.parse($0) }),
    Library(id: "yyjson",
            encode: { try YYJSONEncoder().encode($0) },
            decode: { try YYJSONDecoder().decode($0, from: $1) },
            parseTree: { try YYJSONValue(data: $0) }),
    Library(id: "ikiga",
            encode: { try IkigaJSONEncoder().encode($0) },
            decode: { try IkigaJSONDecoder().decode($0, from: $1) },
            parseTree: { try JSONObject(data: $0) })
]

/// Exercises arbitrary unkeyed Codable children, not the standard-array shortcut.
private struct ProfileUnkeyed: Codable, Equatable, Sendable {
    let values: [Int]
    init(_ values: [Int]) { self.values = values }
    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Int] = []
        while !container.isAtEnd { decoded.append(try container.decode(Int.self)) }
        values = decoded
    }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        for value in values { try container.encode(value) }
    }
}

private func configure() -> Bool {
    let mode = ProcessInfo.processInfo.environment["BENCHMARK_MODE"] ?? "counts"
    switch mode {
    case "counts":
        Benchmark.defaultConfiguration = .init(
            metrics: [.mallocCountTotal],
            warmupIterations: 3, scalingFactor: .one, maxDuration: .seconds(2), maxIterations: 200,
            thresholds: [.mallocCountTotal: .init(relative: [.p90: 2])])
    case "time":
        Benchmark.defaultConfiguration = .init(
            metrics: [.wallClock, .throughput],
            warmupIterations: 5, scalingFactor: .one, maxDuration: .seconds(3), maxIterations: 2_000)
    case "smoke":
        Benchmark.defaultConfiguration = .init(
            metrics: [.wallClock], warmupIterations: 0, scalingFactor: .one, maxDuration: .seconds(1), maxIterations: 1)
    case "profile-memory":
        // Swift 6.4 uses benchmark 1.43.4's malloc interposer for requested
        // bytes. Resident delta is separately OS-sampled, not a hard cap.
        Benchmark.defaultConfiguration = .init(
            metrics: [.mallocBytesCount, .peakMemoryResidentDelta],
            warmupIterations: 3, scalingFactor: .one, maxDuration: .seconds(2), maxIterations: 200)
    case "profile-time":
        // Keep malloc instrumentation out of the principal timing pass.
        Benchmark.defaultConfiguration = .init(
            metrics: [.wallClock, .throughput],
            warmupIterations: 5, scalingFactor: .one, maxDuration: .seconds(3), maxIterations: 2_000)
    default:
        preconditionFailure("Unknown BENCHMARK_MODE '\(mode)'; use counts, time, smoke, profile-memory or profile-time.")
    }
    return mode == "profile-memory" || mode == "profile-time"
}

private func excluded(_ name: String, _ reason: String) {
    // Unsupported is valid information; a wrong result is never timed.
    FileHandle.standardError.write(Data("EXCLUDED \(name): \(reason)\n".utf8))
}

private func register<T: Codable & Equatable & Sendable>(_ fixture: String, _ value: T) {
    let canonical = try! Foundation.JSONEncoder().encode(value)
    for library in libraries {
        // Correctness first: a library must round-trip the fixture exactly before it is timed.
        let encodeName = "encode.\(fixture).\(library.id)"
        if let encoded = try? library.encode(value), (try? Foundation.JSONDecoder().decode(T.self, from: encoded)) == value {
            Benchmark(encodeName) { benchmark in
                for _ in benchmark.scaledIterations { blackHole(try library.encode(value)) }
            }
        } else {
            excluded(encodeName, "output does not decode back to the exact fixture")
        }
        let decodeName = "decode.\(fixture).\(library.id)"
        if let decoded = try? library.decode(T.self, canonical) as? T, decoded == value {
            Benchmark(decodeName) { benchmark in
                for _ in benchmark.scaledIterations { blackHole(try library.decode(T.self, canonical)) }
            }
        } else {
            excluded(decodeName, "decoded model differs from the fixture")
        }
    }
}

// Swift-JSON's direct path (JSONDecodable/JSONEncodable, see DirectConformances.swift),
// reported as library "direct". The `swiftjson` column stays the Codable path.
private func registerDirect<T: Codable & Equatable & Sendable & JSONDecodable & JSONEncodable>(_ fixture: String, _ value: T) {
    let canonical = try! Foundation.JSONEncoder().encode(value)
    let encodeName = "encode.\(fixture).direct"
    if let encoded = try? swiftJSONWriter.encode(value, coding: swiftJSONCoding),
       (try? Foundation.JSONDecoder().decode(T.self, from: encoded)) == value {
        // About 25 mallocs, and the same binary varies by one between launches: more than
        // the relative threshold, so the gate allows exactly that one.
        var configuration = Benchmark.defaultConfiguration
        if configuration.thresholds != nil { configuration.thresholds = [.mallocCountTotal: .init(absolute: [.p90: 1])] }
        Benchmark(encodeName, configuration: configuration) { benchmark in
            for _ in benchmark.scaledIterations { blackHole(try swiftJSONWriter.encode(value, coding: swiftJSONCoding)) }
        }
    } else {
        excluded(encodeName, "output does not decode back to the exact fixture")
    }
    let decodeName = "decode.\(fixture).direct"
    if let decoded = try? swiftJSONParser.decode(T.self, from: canonical, coding: swiftJSONCoding), decoded == value {
        Benchmark(decodeName) { benchmark in
            for _ in benchmark.scaledIterations { blackHole(try swiftJSONParser.decode(T.self, from: canonical, coding: swiftJSONCoding)) }
        }
    } else {
        excluded(decodeName, "decoded model differs from the fixture")
    }
}

private func registerParse(_ fixture: String, _ data: Data) {
    for library in libraries {
        guard (try? library.parseTree(data)) != nil else { excluded("parse.\(fixture).\(library.id)", "rejected the document"); continue }
        Benchmark("parse.\(fixture).\(library.id)") { benchmark in
            for _ in benchmark.scaledIterations { blackHole(try library.parseTree(data)) }
        }
    }
}

let benchmarks: @Sendable () -> Void = {
    let diagnostic = configure()
    if diagnostic {
        register("profileUnkeyed1000", (0..<1_000).map { ProfileUnkeyed([$0, -$0, $0 + 1]) })
    }
    register("item", Fixtures.item())
    register("items100", Fixtures.items(100))
    register("feed500", Fixtures.feed(posts: 500))
    register("geo10k", Fixtures.geometry(points: 10_000))
    registerDirect("item", Fixtures.item())
    registerDirect("items100", Fixtures.items(100))
    registerDirect("feed500", Fixtures.feed(posts: 500))
    registerDirect("geo10k", Fixtures.geometry(points: 10_000))
    registerParse("feed500", try! Foundation.JSONEncoder().encode(Fixtures.feed(posts: 500)))
    registerParse("geo10k", try! Foundation.JSONEncoder().encode(Fixtures.geometry(points: 10_000)))
    registerModules()
}
