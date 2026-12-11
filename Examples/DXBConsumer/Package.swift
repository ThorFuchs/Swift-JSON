// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
let package = Package(
    name: "DXBConsumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [
        .executableTarget(name: "DXBCore", dependencies: [.product(name: "JSON", package: "Swift-JSON")]),
        .executableTarget(name: "DXBSchema", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONSchema", package: "Swift-JSON")]),
        .executableTarget(name: "DXBPath", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONPath", package: "Swift-JSON")]),
        .executableTarget(name: "DXBPatch", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONPatch", package: "Swift-JSON")])
    ],
    swiftLanguageModes: [.v6]
)
