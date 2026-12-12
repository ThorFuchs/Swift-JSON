// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "NumericCalibration",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-JSON", path: "../..")],
    targets: [.executableTarget(name: "NumericCalibration", dependencies: [.product(name: "JSON", package: "Swift-JSON")])],
    swiftLanguageModes: [.v6]
)
