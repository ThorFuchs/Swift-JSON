// SPDX-License-Identifier: Apache-2.0
// Numeric storage is new code; reference JSONNumber.swift was reviewed, not copied.
/// An exact bounded decimal value with optional original JSON spelling.
///
/// Equality and hashing use the mathematical value. Zero has one identity, including
/// negative zero. Large exponents do not require exponent-sized zero storage.
public struct JSONNumber: Sendable, Hashable {
    private enum Storage: Sendable { case integer(Int64), decimal(DecimalComponents) }
    private let storage: Storage
    /// The original admitted JSON token spelling, or nil for constructed numbers.
    public let originalLexeme: String?
    package var components: DecimalComponents {
        switch storage {
        case .integer(let value): return .integer(value)
        case .decimal(let value): return value
        }
    }
    /// Constructs an exact decimal from a trusted Swift integer without a resource budget.
    ///
    /// - Parameters:
    ///   - integer: The exact integer value to represent.
    public init<T: BinaryInteger>(integer: T) {
        if let small = Int64(exactly: integer) { storage = .integer(small) }
        else { storage = .decimal(.integer(integer)) }
        originalLexeme = nil
    }
    package init(components: DecimalComponents, lexeme: String? = nil) {
        storage = .decimal(components); originalLexeme = lexeme
    }
    /// Parses one exact JSON decimal token under finite digit, exponent and work limits.
    /// Equivalent spellings normalize to mathematical identity while retaining the lexeme.
    ///
    /// - Throws: Invalid-number, resource/configuration errors or cancellation.
    ///
    /// - Parameters:
    ///   - text: Encoded input text admitted without repair.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public init(parsing text: String, limits: JSONLimits = .balanced) throws {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        self = try Self.parse(text.utf8, meter: &meter)
    }
    package static func parse<C: Collection>(_ bytes: C, meter: inout JSONWorkMeter) throws -> Self where C.Element == UInt8 {
        // Runs are charged in bulk. Per-byte ceilings (numberTokenBytes, numberDigits,
        // retainedBytes) still fail at the same byte with the same attempted usage, so
        // a run is first charged up to the ceiling and then one unit past it.
        let input = Array(bytes)
        try meter.work(UInt64(input.count), subsystem: .numericWorkUnits)
        try chargeRun(.numberTokenBytes, 0, input.count, meter: &meter)
        var index = 0
        func invalid() -> JSONFailure { .init(.syntax, code: .invalidNumber) }
        guard !input.isEmpty else { throw invalid() }
        let negative = input[0] == 45
        if negative { index += 1 }
        guard index < input.count else { throw invalid() }
        var digits: [UInt8] = []
        digits.reserveCapacity(input.count)
        /// Appends the digit run starting at `index`; returns its length.
        func appendRun(meter: inout JSONWorkMeter) throws -> Int {
            var end = index
            while end < input.count && (48...57).contains(input[end]) { end += 1 }
            let run = end - index
            guard run > 0 else { return 0 }
            try meter.work(UInt64(run), subsystem: .numericWorkUnits)
            try chargeRun(.numberDigits, digits.count, run, meter: &meter)
            for byte in input[index..<end] { digits.append(byte &- 48) }
            index = end
            return run
        }
        if input[index] == 48 {
            try meter.work(subsystem: .numericWorkUnits); try chargeRun(.numberDigits, 0, 1, meter: &meter)
            digits.append(0); index += 1
        } else {
            guard (49...57).contains(input[index]) else { throw invalid() }
            _ = try appendRun(meter: &meter)
        }
        var fractional: Int64 = 0
        if index < input.count && input[index] == 46 {
            index += 1
            let run = try appendRun(meter: &meter)
            guard run > 0 else { throw invalid() }
            fractional = Int64(run)
        }
        var exponent: Int64 = 0
        if index < input.count && (input[index] == 101 || input[index] == 69) {
            index += 1
            var minus = false
            if index < input.count && (input[index] == 43 || input[index] == 45) {
                minus = input[index] == 45; index += 1
            }
            let start = index
            var magnitude: UInt64 = 0
            while index < input.count && (48...57).contains(input[index]) {
                let (scaled, overflow) = magnitude.multipliedReportingOverflow(by: 10)
                guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow,
                    resource: .init(domain: meter.domain, metric: .absoluteExponent,
                        limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
                magnitude = try meter.adding(.absoluteExponent, scaled, UInt64(input[index] - 48))
                index += 1
            }
            try meter.work(UInt64(index - start), subsystem: .numericWorkUnits)
            guard index > start else { throw invalid() }
            exponent = minus ? -Int64(magnitude) : Int64(magnitude)
        }
        guard index == input.count else { throw invalid() }
        let (adjusted, exponentOverflow) = exponent.subtractingReportingOverflow(fractional)
        guard !exponentOverflow else { throw JSONFailure(.resource, code: .counterOverflow,
            resource: .init(domain: meter.domain, metric: .absoluteExponent, limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
        exponent = adjusted
        try meter.require(.absoluteExponent, exponent.magnitude)
        let digitCount = digits.count
        var first = 0
        while first < digits.count && digits[first] == 0 { first += 1 }
        try meter.work(UInt64(first), subsystem: .numericWorkUnits)
        let components: DecimalComponents
        if first == digits.count { try meter.retain(1); components = .init(negative: false, digits: [0], exponent: 0) }
        else {
            var end = digits.count
            while end > first + 1 && digits[end - 1] == 0 { end -= 1 }
            let trailing = digits.count - end
            try meter.work(UInt64(trailing), subsystem: .numericWorkUnits)
            let (next, overflow) = exponent.addingReportingOverflow(Int64(trailing))
            guard !overflow else { throw invalid() }; exponent = next
            try meter.require(.absoluteExponent, exponent.magnitude)
            // Normalize in place: the digit buffer becomes the significand.
            let kept = end - first
            try meter.work(UInt64(kept), subsystem: .numericWorkUnits); try retainRun(UInt64(kept), meter: &meter)
            digits.removeLast(trailing); digits.removeFirst(first)
            components = .init(negative: negative, digits: digits, exponent: exponent)
        }
        try meter.work(UInt64(input.count), subsystem: .numericWorkUnits); try retainRun(UInt64(input.count), meter: &meter)
        let lexeme = String(decoding: input, as: UTF8.self)
        try meter.release(UInt64(input.count) + UInt64(digitCount))
        return Self(components: components, lexeme: lexeme)
    }
    /// Charges a run as a per-byte loop would (`require(metric, current + k)`, then
    /// `retain(1)` for each byte k), in bulk when both ceilings have room and byte by
    /// byte otherwise, so a failure has the same metric and attempted usage.
    private static func chargeRun(_ metric: JSONResourceMetric, _ current: Int, _ run: Int, meter: inout JSONWorkMeter) throws {
        let total = UInt64(current) + UInt64(run)
        let limit = meter.limits[.retainedBytes], used = meter.used(.retainedBytes)
        if total <= meter.limits[metric] && UInt64(run) <= (limit > used ? limit - used : 0) {
            try meter.require(metric, total); try meter.retain(UInt64(run)); return
        }
        for k in 1...max(run, 1) where run > 0 {
            try meter.require(metric, UInt64(current + k)); try meter.retain(1)
        }
    }
    /// Retains a run in bulk; past the retained ceiling it fails at the first byte over it.
    private static func retainRun(_ bytes: UInt64, meter: inout JSONWorkMeter) throws {
        let limit = meter.limits[.retainedBytes], used = meter.used(.retainedBytes)
        let headroom = limit > used ? limit - used : 0
        if bytes > headroom { try meter.retain(headroom); try meter.retain(1) }
        else { try meter.retain(bytes) }
    }
    /// Whether the mathematical value is zero, regardless of its original sign or spelling.
    public var isZero: Bool { components.isZero }
    /// Whether the normalized mathematical value is strictly negative.
    public var isNegative: Bool { components.negative }
    /// Whether the exact decimal has no fractional mathematical part.
    public var isInteger: Bool { isZero || components.exponent >= 0 }
    /// Compares semantic identity without a throwing work budget.
    ///
    /// - Parameters:
    ///   - lhs: The left value.
    ///   - rhs: The right value.
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.components == rhs.components }
    /// Hashes semantic identity; the randomized result is not a persistent digest.
    ///
    /// This protocol operation has no throwing work budget.
    ///
    /// - Parameters:
    ///   - hasher: The caller's randomized Swift hasher.
    public func hash(into hasher: inout Hasher) { hasher.combine(components) }
}

extension JSONNumber: ExpressibleByIntegerLiteral {
    /// Constructs a trusted literal value without a resource budget; bounded operations admit it later.
    ///
    /// - Parameters:
    ///   - value: The value supplied by the caller.
    public init(integerLiteral value: Int64) { self.init(integer: value) }
}
