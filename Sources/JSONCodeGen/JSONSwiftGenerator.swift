// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONSchema

/// How ``JSONSwiftGenerator`` spells the generated types.
public struct JSONSwiftOptions: Sendable {
    /// The Swift type of a `number`. An `integer` is always an `Int`, unless its declared
    /// bounds do not fit one.
    public enum NumberType: String, Sendable, Hashable, CaseIterable {
        /// Foundation's `Decimal`: exact for up to 38 digits.
        case decimal
        /// `Double`: rounds to binary64.
        case double
        /// Swift-JSON's `JSONNumber`: exact for every number with `JSON.Decoder` and
        /// `JSON.Encoder`. Foundation's coders fail for numbers they cannot represent.
        case jsonNumber = "json-number"
    }
    /// The access level of the generated declarations.
    public enum Access: String, Sendable, Hashable {
        /// No modifier, for use inside one module.
        case `internal`
        /// `public` types and members, each struct with a public initializer.
        case `public`
    }
    /// The name of the type for the whole document. It must be a Swift type name.
    public var rootName: String
    /// The access level of the generated declarations.
    public var access: Access = .internal
    /// The Swift type of a `number`.
    public var numbers: NumberType = .decimal
    /// Use `Date`, `UUID` and `URL` for the formats `date-time`, `uuid` and `uri`;
    /// otherwise they stay `String`. A `Date` needs a coder with an ISO 8601 date strategy.
    public var usesFormatTypes = true
    /// Finite limits for the schema and the generated source.
    public var limits: JSONLimits

    /// Creates options.
    /// - Parameters:
    ///   - rootName: The name of the type for the whole document.
    ///   - limits: Finite limits for the schema and the generated source.
    public init(rootName: String = "Root", limits: JSONLimits = .balanced) { self.rootName = rootName; self.limits = limits }
    package var hasValidRootName: Bool { SwiftNames.isTypeName(rootName) }
}

/// Writes Swift `Codable` types for a JSON Schema 2020-12.
///
/// ```swift
/// let schema = try JSONSchemaInference.infer(from: records)
/// let source = try JSONSwiftGenerator(options: .init(rootName: "User")).source(for: schema)
/// ```
///
/// - Objects with `properties` become structs, in schema order. A member is optional when
///   it is not in `required` or may be `null`. Objects without `properties` become dictionaries.
/// - Strings with an `enum` become enums with `String` raw values.
/// - Names follow Swift style: `first_name` becomes `firstName`, with a `CodingKeys` entry.
///   Types are named after their member and nested in the type that uses them; the
///   elements of `addresses` are an `Address`. Targets of `$ref` stay at the top level.
/// - What Swift types cannot express, such as a choice between a string and a number,
///   becomes a `JSON` value with a comment that says why. So does what nests deeper than
///   32 levels. No part of the schema is
///   dropped silently from a member's type.
///
/// The generated code needs Foundation or Swift-JSON only where it uses their types, and
/// works with `JSONDecoder` and `JSON.Decoder`. Encoding omits members that are `nil`, also
/// those the schema requires as `null`. Rules such as `minimum` or `pattern` are
/// not checked by it; validate with the schema for that.
public struct JSONSwiftGenerator: Sendable {
    /// How the generated types are spelled.
    public var options: JSONSwiftOptions
    /// Creates a generator.
    /// - Parameter options: How the generated types are spelled.
    public init(options: JSONSwiftOptions = .init()) { self.options = options }

    /// Writes the source of one Swift file.
    ///
    /// The same schema and options always give the same text.
    ///
    /// - Parameters:
    ///   - schema: The schema to describe. It may refer to itself, not to other documents.
    /// - Returns: Swift source that ends with a newline.
    /// - Throws: A compilation failure when the schema is invalid or refers to other
    ///   documents, configuration failure when `rootName` is not a type name, resource
    ///   failure, or cancellation.
    public func source(for schema: JSONSchemaDocument) throws -> String {
        var meter = try JSONWorkMeter(limits: options.limits, domain: .schemaCompilation)
        return try source(for: schema.raw, meter: &meter)
    }
    package func source(for schema: JSON, meter: inout JSONWorkMeter) throws -> String {
        guard options.hasValidRootName else { throw JSONFailure(.configuration, code: .invalidOperation) }
        // The compiler is the authority on what a valid schema is; the model below relies on it.
        let registry = try JSONSchemaRegistry.checked([], meter: &meter)
        _ = try JSONSchemaCompiler(options: .init(limits: meter.limits)).compile(schema, registry: registry, meter: &meter)
        try meter.resetValueBounds()
        var model = SwiftModel(root: schema, options: options)
        let declarations = try model.build(meter: &meter)
        var writer = SwiftWriter(options: options)
        return try writer.file(declarations, meter: &meter)
    }
}
