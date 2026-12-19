// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Comparative benchmarks; a separate package so Swift-JSON keeps zero root dependencies.
// Competitors are pinned exactly so a pull request only measures Swift-JSON changes.
let package = Package(
    name: "Swift-JSON-Benchmarks",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-JSON", path: "../.."),
        .package(url: "https://github.com/ordo-one/benchmark", exact: "1.43.4"),
        .package(url: "https://github.com/mattt/swift-yyjson", exact: "0.6.1"),
        .package(url: "https://github.com/orlandos-nl/IkigaJSON", exact: "2.5.4")
    ],
    targets: [
        .executableTarget(
            name: "JSONBenchmarks",
            dependencies: [
                .product(name: "JSON", package: "Swift-JSON"),
                .product(name: "JSONInspection", package: "Swift-JSON"),
                .product(name: "JSONPatch", package: "Swift-JSON"),
                .product(name: "JSONPath", package: "Swift-JSON"),
                .product(name: "JSONRendering", package: "Swift-JSON"),
                .product(name: "JSONSchema", package: "Swift-JSON"),
                .product(name: "Benchmark", package: "benchmark"),
                .product(name: "YYJSON", package: "swift-yyjson"),
                .product(name: "IkigaJSON", package: "IkigaJSON")
            ],
            path: "Benchmarks/JSONBenchmarks",
            plugins: [.plugin(name: "BenchmarkPlugin", package: "benchmark")]
        )
    ],
    swiftLanguageModes: [.v6]
)
