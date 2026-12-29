// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Swift-JSON",
    platforms: [.macOS(.v15), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "JSON", targets: ["JSON"]),
        .library(name: "JSONSchema", targets: ["JSONSchema"]),
        .library(name: "JSONSchemaExamples", targets: ["JSONSchemaExamples"]),
        .library(name: "JSONStreaming", targets: ["JSONStreaming"]),
        .library(name: "JSONPatch", targets: ["JSONPatch"]),
        .library(name: "JSONRendering", targets: ["JSONRendering"]),
        .library(name: "JSONBridges", targets: ["JSONBridges"]),
        .library(name: "JSONPath", targets: ["JSONPath"]),
        .library(name: "JSONInspection", targets: ["JSONInspection"]),
        .library(name: "JSONTransform", targets: ["JSONTransform"]),
        .library(name: "JSONValueDSL", targets: ["JSONValueDSL"]),
        .library(name: "JSONSchemaDSL", targets: ["JSONSchemaDSL"]),
        .library(name: "JSONFoundationModels", targets: ["JSONFoundationModels"]),
        .library(name: "JSONCommands", targets: ["JSONCommands"]),
        .library(name: "JSONCodeGen", targets: ["JSONCodeGen"]),
        .library(name: "JSONCBOR", targets: ["JSONCBOR"]),
        .executable(name: "swift-json", targets: ["JSONCLI"])
    ],
    targets: [
        .target(name: "JSON"),
        .target(name: "JSONDSLCore", dependencies: ["JSON"]),
        .target(name: "JSONValueDSL", dependencies: ["JSON", "JSONDSLCore"]),
        .target(name: "JSONSchemaDSL", dependencies: ["JSON", "JSONSchema", "JSONDSLCore"]),
        .testTarget(name: "JSONDSLTests", dependencies: ["JSON", "JSONSchema", "JSONDSLCore", "JSONValueDSL", "JSONSchemaDSL"]),
        // Since 2.0, JSONInspection also owns traversal (formerly the JSONNavigation product).
        .target(name: "JSONInspection", dependencies: ["JSON"]),
        .testTarget(name: "JSONInspectionTests", dependencies: ["JSONInspection", "JSON"], resources: [.copy("ProjectionFixtures"), .copy("P2Fixtures"), .copy("GraphFixtures"), .copy("StoreFixtures")]),
        .testTarget(name: "JSONNavigationTests", dependencies: ["JSONInspection", "JSON"], exclude: ["Fixtures"]),
        .target(name: "JSONBridges", dependencies: ["JSON"]),
        // Foundation Models bridge (since 2.0); the framework half compiles only where FoundationModels exists.
        .target(name: "JSONFoundationModels", dependencies: ["JSON", "JSONSchema"]),
        .testTarget(name: "JSONFoundationModelsTests", dependencies: ["JSONFoundationModels", "JSON", "JSONSchema", "JSONSchemaDSL"]),
        .testTarget(name: "JSONIntegrationTests", dependencies: ["JSON", "JSONSchema", "JSONStreaming", "JSONPatch", "JSONInspection", "JSONTransform", "JSONValueDSL", "JSONSchemaDSL"]),
        .testTarget(name: "JSONBridgesTests", dependencies: ["JSONBridges", "JSON"]),
        // Released opt-in RFC 9535 JSONPath product (since 1.11.0).
        .target(name: "JSONPath", dependencies: ["JSON", "JSONRegexRuntime"]),
        .testTarget(name: "JSONPathTests", dependencies: ["JSONPath", "JSON"]),
        .target(name: "JSONRegexRuntime", dependencies: ["JSON"]),
        .target(name: "JSONSchema", dependencies: ["JSON", "JSONRegexRuntime"], exclude: ["Resources/Draft2020-12"]),
        .target(name: "JSONSchemaExamples", dependencies: ["JSON", "JSONSchema"]),
        .testTarget(name: "JSONSchemaExamplesTests", dependencies: ["JSONSchemaExamples", "JSON", "JSONSchema"]),
        // Swift types from a schema (since 2.2).
        .target(name: "JSONCodeGen", dependencies: ["JSON", "JSONSchema"]),
        .testTarget(name: "JSONCodeGenTests", dependencies: ["JSONCodeGen", "JSON", "JSONSchema"]),
        // CBOR, RFC 8949 (since 2.3).
        .target(name: "JSONCBOR", dependencies: ["JSON"]),
        .testTarget(name: "JSONCBORTests", dependencies: ["JSONCBOR", "JSON"]),
        .target(name: "JSONStreaming", dependencies: ["JSON"]),
        .target(name: "JSONPatch", dependencies: ["JSON"]),
        .target(name: "JSONRendering", dependencies: ["JSON"], exclude: ["Assets"]),
        .target(name: "JSONFilterRuntime", dependencies: ["JSON"]),
        .target(name: "JSONTransform", dependencies: ["JSON", "JSONFilterRuntime"]),
        .testTarget(name: "JSONTransformTests", dependencies: ["JSON", "JSONTransform", "JSONFilterRuntime"]),
        .target(name: "JSONCLIEngine", dependencies: ["JSON", "JSONSchema", "JSONStreaming", "JSONPatch", "JSONRendering", "JSONFilterRuntime", "JSONTransform", "JSONPath", "JSONInspection", "JSONCodeGen", "JSONSchemaExamples", "JSONCBOR"]),
        // Since 2.1, the CLI commands are the public JSONCommands library; the engine does
        // no I/O itself. JSONCLIHost holds the POSIX host only the executable uses.
        .target(name: "JSONCommands", dependencies: ["JSON", "JSONCLIEngine"]),
        .target(name: "JSONCLIHost", dependencies: ["JSONCLIEngine", "JSONFilterRuntime"]),
        .executableTarget(name: "JSONCLI", dependencies: ["JSONCLIHost"]),
        .testTarget(name: "JSONCLITests", dependencies: ["JSONCLIEngine", "JSONCLIHost", "JSONFilterRuntime", "JSON", "JSONPatch", "JSONSchema", "JSONRendering"]),
        .testTarget(name: "JSONCommandsTests", dependencies: ["JSONCommands", "JSON"]),
        .testTarget(name: "JSONRenderingTests", dependencies: ["JSONRendering", "JSON"], resources: [.copy("Fixtures")]),
        .testTarget(name: "JSONTests", dependencies: ["JSON"], exclude: ["ImplementationPlan.md"]),
        .testTarget(name: "JSONSchemaTests", dependencies: ["JSONSchema"], exclude: ["ImplementationPlan.md"]),
        .testTarget(name: "JSONStreamingTests", dependencies: ["JSONStreaming"], exclude: ["ImplementationPlan.md"]),
        .testTarget(name: "JSONPatchTests", dependencies: ["JSONPatch"], exclude: ["ImplementationPlan.md"]),
        .testTarget(name: "JSONRegexRuntimeTests", dependencies: ["JSONRegexRuntime"], exclude: ["ImplementationPlan.md"])
    ],
    swiftLanguageModes: [.v6]
)
