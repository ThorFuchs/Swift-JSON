// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "JSONPathQualification",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [.executableTarget(name: "JSONPathConsumer", dependencies: [
        .product(name: "JSON", package: "Swift-JSON"),
        .product(name: "JSONPath", package: "Swift-JSON")
    ])],
    swiftLanguageModes: [.v6]
)
