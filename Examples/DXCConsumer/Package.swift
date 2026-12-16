// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
let package = Package(
    name: "DXCConsumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [
        .executableTarget(name: "DXCCore", dependencies: [.product(name: "JSON", package: "Swift-JSON")]),
        .executableTarget(name: "DXCPath", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONPath", package: "Swift-JSON")]),
        .executableTarget(name: "DXCSchema", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONSchema", package: "Swift-JSON")]),
        .executableTarget(name: "DXCTransform", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONTransform", package: "Swift-JSON")]),
        .executableTarget(name: "DXCInspection", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONInspection", package: "Swift-JSON")]),
        .executableTarget(name: "DXCNavigation", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONInspection", package: "Swift-JSON")]),
        .executableTarget(name: "DXCHTML", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONRendering", package: "Swift-JSON")]),
        .executableTarget(name: "DXCExamples", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONSchemaExamples", package: "Swift-JSON")]),
    ],
    swiftLanguageModes: [.v6]
)
