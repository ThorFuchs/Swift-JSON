// SPDX-License-Identifier: Apache-2.0
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
/// Strategies and finite limits for native value-based Codable.
///
/// Caller Codable callbacks remain caller work. User information must be Sendable;
/// mutable encoding and decoding state is owned by each invocation.
public struct JSONCodingOptions: Sendable {
    /// Date representations, shared by the Codable and the `JSONDecodable` paths.
    public enum DateStrategy: Sendable {
        /// Use the Date type's own form: seconds since 2001-01-01 as a number.
        case deferredToDate
        /// Seconds since the Unix epoch as a finite number.
        case secondsSince1970
        /// Milliseconds since the Unix epoch as a finite number.
        case millisecondsSince1970
        /// Bounded UTC ISO-8601 text with fractional seconds and four-digit years.
        case iso8601
        /// Caller conversions between a date and its JSON value.
        ///
        /// Each conversion runs once per date and is caller work; its errors propagate.
        case custom(encode: @Sendable (Date) throws -> JSON, decode: @Sendable (JSON) throws -> Date)
        /// Dates as text in a parseable format style, such as `Date.ISO8601FormatStyle`
        /// or `Date.VerbatimFormatStyle`.
        ///
        /// - Parameter style: The style that formats and parses the text.
        /// - Returns: A custom strategy that writes and reads strings in that style.
        public static func formatted<Style: ParseableFormatStyle & Sendable>(_ style: Style) -> DateStrategy
        where Style.FormatInput == Date, Style.FormatOutput == String, Style.Strategy: Sendable {
            .custom(encode: { .string(style.format($0)) }, decode: { value in
                guard case .string(let text) = value else {
                    throw DecodingError.typeMismatch(Date.self, .init(codingPath: [], debugDescription: "Expected date text"))
                }
                return try style.parseStrategy.parse(text)
            })
        }
    }
    /// Data representations, shared by the Codable and the `JSONDecodable` paths.
    public enum DataStrategy: Sendable {
        /// Strict, natively metered Base64 text.
        case base64
        /// Use the Data type's own form: an array of byte numbers.
        case deferredToData
        /// Caller conversions between bytes and their JSON value.
        ///
        /// Each conversion runs once per value and is caller work; its errors propagate.
        case custom(encode: @Sendable (Data) throws -> JSON, decode: @Sendable (JSON) throws -> Data)
    }
    /// How member names of models map to JSON member names.
    ///
    /// Applies to Codable models, including `[String: Value]` dictionaries, as in
    /// Foundation. Models that are only `JSONDecodable` or `JSONEncodable` spell
    /// their JSON names themselves, for example with `@JSONName`; `JSON.Decoder`
    /// and `JSON.Encoder` send models that are both through the Codable path when
    /// a key strategy is set.
    public enum KeyStrategy: Sendable {
        /// Member names are used unchanged.
        case useDefaultKeys
        /// `camelCase` model names are written as `snake_case` JSON names.
        ///
        /// Decoding looks each model name up by its snake_case form, so a name such
        /// as `imageURL` finds `image_url` in both directions. `allKeys` lists JSON
        /// names converted back to camelCase.
        case snakeCase
        /// Caller conversions in both directions.
        ///
        /// `encode` maps a model name to its JSON name and is also used to find a
        /// model name's member when decoding; `decode` maps a JSON name back for `allKeys`.
        case custom(encode: @Sendable (String) -> String, decode: @Sendable (String) -> String)
        /// Foundation's spelling of `snakeCase` for encoders.
        public static var convertToSnakeCase: KeyStrategy { .snakeCase }
        /// Foundation's spelling of `snakeCase` for decoders.
        public static var convertFromSnakeCase: KeyStrategy { .snakeCase }
    }
    /// What happens to infinities and NaN, which JSON numbers cannot spell.
    public enum NonFiniteFloatStrategy: Sendable {
        /// Encoding a non-finite value fails; decoding accepts only JSON numbers.
        case `throw`
        /// Non-finite values are written as these strings, and these strings are read back.
        case convertToString(positiveInfinity: String, negativeInfinity: String, nan: String)
        /// Foundation's spelling of `convertToString` for decoders.
        ///
        /// - Parameters:
        ///   - positiveInfinity: The text that reads as positive infinity.
        ///   - negativeInfinity: The text that reads as negative infinity.
        ///   - nan: The text that reads as NaN.
        /// - Returns: The equivalent `convertToString` strategy.
        public static func convertFromString(positiveInfinity: String, negativeInfinity: String, nan: String) -> NonFiniteFloatStrategy {
            .convertToString(positiveInfinity: positiveInfinity, negativeInfinity: negativeInfinity, nan: nan)
        }
    }
    /// Finite capacities and work quotas applied to library-owned operations.
    public var limits: JSONLimits
    /// The representation used for native Date coding.
    public var dateStrategy: DateStrategy
    /// The representation used for native Data coding.
    public var dataStrategy: DataStrategy
    /// Caller context forwarded to Codable callbacks; stored values must be Sendable.
    public var userInfo: [CodingUserInfoKey: any Sendable]
    /// What `JSONDecodable` models do with members outside their fields.
    public enum UnknownMemberPolicy: Sendable {
        /// Skip the member after checking its value like any other.
        case ignore
        /// Fail with a `DecodingError` at the member.
        case reject
    }
    /// What `JSONDecodable` models do with unknown members; Codable models always ignore them.
    public var unknownMembers: UnknownMemberPolicy = .ignore
    /// How Codable member names map to JSON member names.
    public var keyStrategy: KeyStrategy = .useDefaultKeys
    /// What happens to infinities and NaN in either direction.
    public var nonFiniteFloats: NonFiniteFloatStrategy = .throw
    /// Creates the value configuration; finite limits are checked at operation entry.
    ///
    /// - Parameters:
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    ///   - dateStrategy: The Date coding representation.
    ///   - dataStrategy: The Data coding representation.
    ///   - userInfo: Sendable caller context.
    ///   - keyStrategy: How Codable member names map to JSON member names.
    ///   - nonFiniteFloats: What happens to infinities and NaN.
    public init(limits: JSONLimits = .balanced, dateStrategy: DateStrategy = .deferredToDate,
                dataStrategy: DataStrategy = .base64, userInfo: [CodingUserInfoKey: any Sendable] = [:],
                keyStrategy: KeyStrategy = .useDefaultKeys, nonFiniteFloats: NonFiniteFloatStrategy = .throw) {
        self.limits = limits; self.dateStrategy = dateStrategy; self.dataStrategy = dataStrategy; self.userInfo = userInfo
        self.keyStrategy = keyStrategy; self.nonFiniteFloats = nonFiniteFloats
    }
}
package final class JSONCodingState {
    /// Invocation-confined: one encode or decode call owns this state, and every
    /// access is a short synchronous borrow that never overlaps another, so dynamic
    /// exclusivity tracking would only add per-call TLS traffic. The one unchecked
    /// declaration is wrapped by `meter`, so this invariant is stated in one place.
    @exclusivity(unchecked) private var ledgerMeter: JSONWorkMeter
    package var meter: JSONWorkMeter {
        _read { yield unsafe ledgerMeter }
        _modify { yield unsafe &ledgerMeter }
    }
    package private(set) var options: JSONCodingOptions { didSet { plainKeys = options.usesDefaultKeys } }
    /// Member names pass through unchanged; read on every keyed container call.
    package private(set) var plainKeys = true
    /// The JSON member name for a model key under the configured key strategy.
    @inline(__always) package func jsonName(_ key: any CodingKey) throws -> String {
        if plainKeys || key is JSONVerbatimKey { return key.stringValue }
        return try options.jsonName(key.stringValue, meter: &meter)
    }
    package var failure: (any Error)? { didSet { unsafe ready = failure == nil && prepared } }
    package private(set) var bridgedUserInfo: [CodingUserInfoKey: Any] = [:]
    private var prepared = false { didSet { unsafe ready = failure == nil && prepared } }
    /// No latched failure and userInfo admitted: `check` only needs the meter checkpoint.
    @exclusivity(unchecked) private var ready = false
    private var preparedBytes: UInt64 = 0
    /// Finished child encoders kept for reuse, one per depth (see `JSONNativeEncoder.child`).
    /// They point to their parents and this state, so `releaseSpareEncoders()` ends each encode.
    @exclusivity(unchecked) private var storedSpareEncoders: [JSONNativeEncoder?] = []
    private var spareEncoders: [JSONNativeEncoder?] {
        _read { yield unsafe storedSpareEncoders }
        _modify { yield unsafe &storedSpareEncoders }
    }
    package func takeSpareEncoder(depth: Int) -> JSONNativeEncoder? {
        guard depth < spareEncoders.count, let spare = spareEncoders[depth] else { return nil }
        spareEncoders[depth] = nil
        return spare
    }
    package func keepSpareEncoder(_ encoder: JSONNativeEncoder, depth: Int) {
        guard keepsSpareEncoders else { return }
        while spareEncoders.count <= depth { spareEncoders.append(nil) }
        spareEncoders[depth] = encoder
    }
    package func releaseSpareEncoders() { spareEncoders = [] }
    /// Ends the document. An encoder the caller kept may still be used, but leaves no spare behind.
    package func endSpareEncoders() { keepsSpareEncoders = false; releaseSpareEncoders() }
    private var keepsSpareEncoders = true
    package init(options: JSONCodingOptions, meter: consuming JSONWorkMeter) {
        self.options = options; unsafe self.ledgerMeter = meter
        plainKeys = options.usesDefaultKeys
    }
    /// Trades this state's ledger for the caller's. A composed operation lends its
    /// ledger to a scope this way and takes it back with a second call.
    package func exchangeLedger(_ other: inout JSONWorkMeter) { swap(&meter, &other) }
    @inline(__always) package func check() throws {
        if unsafe ready { try meter.checkpoint() } else { try prepare() }
    }
    /// `check` without the cancellation probe, for one value of a loop whose charged
    /// work observes cancellation once per quantum.
    @inline(__always) package func checkFailure() throws {
        if unsafe !ready { try prepare() }
    }
    @inline(never) private func prepare() throws {
        if let failure { throw failure }; try meter.checkpoint()
        if !prepared {
            try meter.require(.objectMembers, UInt64(options.userInfo.count))
            for (key, value) in options.userInfo {
                let before = meter.used(.retainedBytes)
                try JSONAdmission.text(key.rawValue, key: true, meter: &meter, owned: true)
                try meter.work(); try meter.retain(JSONLogicalWeights.member)
                bridgedUserInfo[key] = value
                preparedBytes += meter.used(.retainedBytes) - before
            }
            prepared = true
        }
    }
    package func withOptions<T>(_ requested: JSONCodingOptions, _ body: () throws -> T) throws -> T {
        try meter.restrict(to: requested.limits)
        let oldOptions = options, oldInfo = bridgedUserInfo, oldPrepared = prepared, oldBytes = preparedBytes
        options = requested; bridgedUserInfo = [:]; prepared = false; preparedBytes = 0
        func restore() throws {
            try meter.release(preparedBytes)
            options = oldOptions; bridgedUserInfo = oldInfo; prepared = oldPrepared; preparedBytes = oldBytes
        }
        do {
            try check(); let result = try body(); try check(); try restore(); return result
        } catch { try restore(); throw error }
    }
    package func latch(_ action: () throws -> Void) { do { try action() } catch { if failure == nil { failure = error } } }
    package func path(_ path: [any CodingKey], appending key: any CodingKey) throws -> [any CodingKey] {
        try check(); try meter.require(.maxDepth, UInt64(path.count) + 1)
        var result: [any CodingKey] = []
        for part in path { try meter.work(); try meter.retain(16); result.append(part) }
        try JSONAdmission.text(key.stringValue, key: true, meter: &meter, owned: true)
        try meter.retain(16); result.append(key); return result
    }
}
package struct JSONCodingKey: CodingKey {
    package let stringValue: String
    package let intValue: Int?
    package init(_ string: String) { stringValue = string; intValue = nil }
    package init(index: Int) { stringValue = String(index); intValue = index }
    package init?(stringValue: String) { self.init(stringValue) }
    package init?(intValue: Int) { self.init(index: intValue) }
}
