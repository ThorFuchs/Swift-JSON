// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "SwiftJSONKitMacroRecipes",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-JSON-Macros.git", exact: "2.1.0"),
        // Only an exact reproduction needs this line; the macro package brings Swift-JSON along.
        .package(url: "https://github.com/ThorFuchs/Swift-JSON.git", exact: "2.2.0")
    ],
    targets: [.executableTarget(name: "MacrosConsumer", dependencies: [
        .product(name: "JSONMacros", package: "swift-json-macros"),
        .product(name: "JSONPathMacros", package: "swift-json-macros"),
        .product(name: "JSONSchemaMacros", package: "swift-json-macros"),
        .product(name: "JSON", package: "swift-json")
    ])],
    swiftLanguageModes: [.v6]
)
