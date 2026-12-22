// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0
// The runnable programs of the documentation website. Scripts/documentation_gallery.py
// builds this package against the documented commit and compares every output.
import PackageDescription

func program(_ name: String, _ products: String...) -> Target {
    .executableTarget(name: name, dependencies: (["JSON"] + products).map { .product(name: $0, package: "Swift-JSON") })
}

let package = Package(
    name: "SwiftJSONGallery",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [
        program("ExactOrder"),
        program("StrictInput"),
        program("SchemaValid", "JSONSchema"),
        program("SchemaDiagnostics", "JSONSchema"),
        program("PatchApply", "JSONPatch"),
        program("PatchRejected", "JSONPatch"),
        program("PathQuery", "JSONPath"),
        program("InputBudget"),
        program("StreamComplete", "JSONStreaming"),
        program("StreamTruncated", "JSONStreaming")
    ],
    swiftLanguageModes: [.v6]
)
