// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationModels) && (os(macOS) || os(iOS) || os(visionOS))
import FoundationModels
import JSON
import JSONSchema

@available(macOS 26.0, iOS 26.0, visionOS 26.0, *)
extension JSON {
    /// Reads completed generated content as an exact JSON value.
    ///
    /// The content's JSON representation is parsed strictly under `limits`. Content
    /// that is still streaming is rejected rather than guessed at.
    /// - Parameters:
    ///   - content: Completed content from a model response, a tool call or a `Generable` value.
    ///   - limits: Finite inclusive limits for the conversion.
    /// - Throws: ``JSONGenerationFailure`` with reason `incompleteContent`, a parse or
    ///   resource `JSONFailure`, or cancellation.
    public init(_ content: GeneratedContent, limits: JSONLimits = .balanced) throws {
        self = try JSONGenerationBoundary.importJSON(limits: limits) { try Self.completedJSON(content) }
    }

    /// Reads the generated content of a `Generable` value, or any other convertible value.
    /// - Parameters:
    ///   - value: The value whose `generatedContent` to read.
    ///   - limits: Finite inclusive limits for the conversion.
    /// - Throws: The same failures as ``init(_:limits:)``.
    public init(generable value: some ConvertibleToGeneratedContent, limits: JSONLimits = .balanced) throws {
        try self.init(value.generatedContent, limits: limits)
    }

    /// Converts this value into generated content without losing anything.
    ///
    /// The framework keeps numbers as binary64 and may merge canonically equivalent
    /// object keys. The conversion reads the framework's representation back and
    /// throws instead of returning content that differs from this value.
    /// - Parameter limits: Finite inclusive limits for the conversion.
    /// - Returns: Content that represents exactly this value.
    /// - Throws: ``JSONGenerationFailure`` with reason `changedValue` or
    ///   `frameworkRejected`, a resource `JSONFailure`, or cancellation.
    public func generatedContent(limits: JSONLimits = .balanced) throws -> GeneratedContent {
        // The framework treats a number at the very end of its text as unfinished,
        // because more digits could follow. The trailing newline ends it.
        try JSONGenerationBoundary.export(self, limits: limits,
                                          make: { try GeneratedContent(json: $0 + "\n") },
                                          read: Self.completedJSON)
    }

    /// Creates a `Generable` value, or any other convertible type, from this value.
    /// - Parameters:
    ///   - type: The type to create.
    ///   - limits: Finite inclusive limits for the conversion.
    /// - Returns: The value the type creates from the exact generated content.
    /// - Throws: The failures of ``generatedContent(limits:)``; errors thrown by the
    ///   type's own initializer propagate unchanged.
    public func generable<T: ConvertibleFromGeneratedContent>(_ type: T.Type = T.self,
                                                               limits: JSONLimits = .balanced) throws -> T {
        try T(generatedContent(limits: limits))
    }

    private static func completedJSON(_ content: GeneratedContent) throws -> String {
        guard content.isComplete else { throw JSONGenerationFailure(.incompleteContent) }
        return content.jsonString
    }
}

@available(macOS 26.0, iOS 26.0, visionOS 26.0, *)
extension GenerationSchema {
    /// Creates a generation schema from a JSON Schema inside the generation profile.
    ///
    /// The schema is compiled as Draft 2020-12, checked against
    /// ``JSONGenerationSchemaProfile`` and then decoded by the framework. Use the same
    /// compiled schema to validate what the model returns.
    /// - Parameters:
    ///   - document: The schema, for example from JSONSchemaDSL's `document()`.
    ///   - limits: Finite inclusive limits for compilation, the profile check and decoding.
    /// - Throws: `JSONSchemaCompilationFailure`, ``JSONGenerationFailure`` naming the
    ///   first unsupported declaration or `frameworkRejected`, a resource failure, or cancellation.
    public init(jsonSchema document: JSONSchemaDocument, limits: JSONLimits = .balanced) throws {
        _ = try JSONSchemaCompiler(options: .init(limits: limits)).compile(document)
        try JSONGenerationSchemaProfile.check(document.raw, limits: limits)
        self = try JSONGenerationBoundary.foreign {
            try JSONValueDecoder(options: .init(limits: limits)).decode(GenerationSchema.self, from: document.raw)
        }
    }

    /// Creates a generation schema from a raw JSON Schema inside the generation profile.
    /// - Parameters:
    ///   - schema: The raw JSON Schema object.
    ///   - limits: Finite inclusive limits for compilation, the profile check and decoding.
    /// - Throws: The failures of the `JSONSchemaDocument` overload.
    public init(jsonSchema schema: JSON, limits: JSONLimits = .balanced) throws {
        try self.init(jsonSchema: JSONSchemaDocument(schema, limits: limits), limits: limits)
    }

    /// The JSON Schema this generation schema describes, for example of a `Generable` type.
    ///
    /// Compile the result with JSONSchema to validate model output or data from elsewhere
    /// against the same contract.
    /// - Parameter limits: Finite inclusive limits for the encoding.
    /// - Returns: The framework's JSON Schema representation as an exact value.
    /// - Throws: A coding or resource failure, or cancellation.
    public func jsonSchema(limits: JSONLimits = .balanced) throws -> JSON {
        try JSONValueEncoder(options: .init(limits: limits)).encode(self)
    }
}
#endif
