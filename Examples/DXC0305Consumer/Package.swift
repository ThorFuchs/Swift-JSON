// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
let package = Package(
    name: "DXC0305Consumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [
        .executableTarget(name: "DXCCompleteTransform", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONTransform", package: "Swift-JSON")]),
        .executableTarget(name: "DXCCompleteStreaming", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONStreaming", package: "Swift-JSON")]),
        .executableTarget(name: "DXCRenderingPresets", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONRendering", package: "Swift-JSON")]),
        .executableTarget(name: "DXIQIntegration", dependencies: [.product(name: "JSON", package: "Swift-JSON"), .product(name: "JSONPath", package: "Swift-JSON"), .product(name: "JSONPatch", package: "Swift-JSON"), .product(name: "JSONSchema", package: "Swift-JSON"), .product(name: "JSONTransform", package: "Swift-JSON"), .product(name: "JSONStreaming", package: "Swift-JSON"), .product(name: "JSONRendering", package: "Swift-JSON")]),
    ],
    swiftLanguageModes: [.v6]
)
