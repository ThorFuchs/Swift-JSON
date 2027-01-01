// SPDX-License-Identifier: Apache-2.0
// Numeric storage is new code; reference JSONNumber.swift was reviewed, not copied.
/// An exact bounded decimal value with optional original JSON spelling.
///
/// Equality and hashing use the mathematical value. Zero has one identity, including
/// negative zero. Large exponents do not require exponent-sized zero storage.
public struct JSONNumber: Sendable, Hashable {
    // A normalized coefficient of at most 19 digits is stored inline (`small`);
    // longer coefficients keep their digit array. Every normalized value with a
    // short coefficient uses `small`, so equal values share one storage case.
    package enum Storage: Sendable { case small(SmallDecimal), decimal(DecimalComponents) }
    private let storage: Storage
    /// The admitted spelling, or a marker for constructed numbers: nil for an
    /// integer source, the empty string (never an admitted token, and free to
    /// store) for a binary floating-point source. Keeps `JSONNumber` at 40 bytes.
    private let lexeme: String?
    /// The original admitted JSON token spelling, or nil for constructed numbers.
    public var originalLexeme: String? {
        guard let lexeme, !lexeme.isEmpty else { return nil }
        return lexeme
    }
    /// Whether the number came from a floating-point source rather than an integer.
    ///
    /// True when the number was built from a `Double` or `Float` (by the Codable
    /// encoders or ``fromFiniteDouble(_:limits:)``), or when its
    /// ``originalLexeme`` has a fraction or an exponent (`2.0`, `1e3`), as most JSON
    /// readers treat such a token as a float. Equality, hashing and the written
    /// spelling ignore it: `2.0` and `2` are equal, and a `Double` 2.0 is written `2`.
    /// A `Double` or `Float` negative zero keeps its sign in ``originalLexeme`` (`-0.0`).
    public var isFloatingPoint: Bool {
        guard let lexeme else { return false }
        return lexeme.isEmpty || lexeme.utf8.contains { $0 == 46 || $0 | 0x20 == 101 }
    }
    package var components: DecimalComponents {
        switch storage {
        case .small(let value): return value.components
        case .decimal(let value): return value
        }
    }
    /// The inline form, when the normalized coefficient has at most 19 digits.
    package var small: SmallDecimal? {
        if case .small(let value) = storage { return value }
        return nil
    }
    /// The number of digits in the normalized coefficient, without building components.
    package var coefficientDigitCount: Int {
        switch storage {
        case .small(let value): return value.digitCount
        case .decimal(let value): return value.digits.count
        }
    }
    /// The normalized decimal exponent, without building components.
    package var normalizedExponent: Int64 {
        switch storage {
        case .small(let value): return value.exponent
        case .decimal(let value): return value.exponent
        }
    }
    /// Constructs an exact decimal from a trusted Swift integer without a resource budget.
    ///
    /// - Parameters:
    ///   - integer: The exact integer value to represent.
    public init<T: BinaryInteger>(integer: T) {
        if let magnitude = UInt64(exactly: integer.magnitude),
           case let value = SmallDecimal(negative: integer < 0, magnitude: magnitude, exponent: 0),
           value.coefficient < SmallDecimal.coefficientLimit {
            storage = .small(value)
        } else { storage = .decimal(.integer(integer)) }
        lexeme = nil
    }
    package init(components: DecimalComponents, lexeme: String? = nil) {
        if let small = SmallDecimal(normalized: components) { storage = .small(small) }
        else { storage = .decimal(components) }
        self.lexeme = lexeme
    }
    package init(small: SmallDecimal, lexeme: String? = nil, floatingPoint: Bool = false) {
        storage = .small(small); self.lexeme = Self.marked(lexeme, floatingPoint)
    }
    /// The same value and spelling, marked as built from a binary floating-point value.
    package var markedFloatingPoint: Self {
        Self(storage: storage, lexeme: lexeme, floatingPoint: true)
    }
    /// A constructed floating-point number without spelling stores the empty marker.
    @inline(__always)
    private static func marked(_ lexeme: String?, _ floatingPoint: Bool) -> String? {
        floatingPoint && lexeme == nil ? "" : lexeme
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
        self = try Self.parse(text, meter: &meter)
    }
    package static func parse<C: Collection>(_ bytes: C, meter: inout JSONWorkMeter) throws -> Self where C.Element == UInt8 {
        let storage = try parseStorage(bytes, meter: &meter)
        return Self(storage: storage, lexeme: String(decoding: bytes, as: UTF8.self))
    }
    /// The common token in one tight pass: at most 19 significant digits, a short
    /// exponent, and every ceiling far enough away that no charge can fail part way.
    /// Charges the same totals and peak as `parseStorage` in bulk; nil sends the
    /// token to `parseStorage` (any malformed or near-limit token goes there).
    package static func parseShort(_ bytes: [UInt8], _ start: Int, _ end: Int, meter: inout JSONWorkMeter) throws -> Storage? {
        guard end - start <= 64, let scan = TokenScan(bytes, start, end), scan.end == end else { return nil }
        return try scan.charge(meter: &meter)
    }
    /// One pass over a short number token starting at `start`, up to the first byte
    /// that cannot continue it (before `limit`). No charges: `charge` makes them.
    package struct TokenScan {
        package let end: Int
        let negative: Bool
        let coefficient: UInt64
        let count: Int, digitCount: Int, kept: Int, exponentRun: Int
        let exponent: Int, adjusted: Int, normalized: Int
        @inline(__always)
        package init?(_ bytes: [UInt8], _ start: Int, _ limit: Int) {
            var index = start
            guard index < limit else { return nil }
            let negative = bytes[index] == 45
            if negative { index += 1 }
            guard index < limit else { return nil }
            // Every digit goes into the coefficient: with at most 19 digits it cannot
            // overflow. Longer tokens (even with few significant digits) take parseStorage.
            var digitCount = 0, fractional = 0, leading = 0
            var coefficient: UInt64 = 0
            if bytes[index] == 48 { digitCount = 1; leading = 1; index += 1 }
            else {
                guard bytes[index] &- 49 < 9 else { return nil }
                // Eight digits at a time; past 19 digits the token is refused below,
                // so a wrapped coefficient is never used.
                while let eight = JSONSWAR.eightDigits(bytes, at: index, limit: limit) {
                    coefficient = coefficient &* 100_000_000 &+ eight; digitCount += 8; index += 8
                }
                while index < limit, case let value = bytes[index] &- 48, value < 10 {
                    coefficient = coefficient &* 10 &+ UInt64(value); digitCount += 1; index += 1
                }
            }
            if index < limit && bytes[index] == 46 {
                index += 1
                let before = digitCount
                // Zeros before the first significant digit are leading; from there on the
                // digits go eight at a time, then one by one.
                if coefficient == 0 {
                    while index < limit && bytes[index] == 48 { digitCount += 1; leading += 1; index += 1 }
                }
                while let eight = JSONSWAR.eightDigits(bytes, at: index, limit: limit) {
                    coefficient = coefficient &* 100_000_000 &+ eight; digitCount += 8; index += 8
                }
                while index < limit, case let value = bytes[index] &- 48, value < 10 {
                    coefficient = coefficient &* 10 &+ UInt64(value); digitCount += 1; index += 1
                }
                fractional = digitCount - before
                guard fractional > 0 else { return nil }
            }
            guard digitCount <= 19 else { return nil }
            var exponent = 0, exponentRun = 0
            if index < limit && (bytes[index] | 0x20) == 101 {
                index += 1
                var minus = false
                if index < limit && (bytes[index] == 43 || bytes[index] == 45) { minus = bytes[index] == 45; index += 1 }
                while index < limit, case let value = bytes[index] &- 48, value < 10 {
                    exponent = exponent * 10 + Int(value); exponentRun += 1; index += 1
                    guard exponentRun <= 6 else { return nil }
                }
                guard exponentRun > 0 else { return nil }
                if minus { exponent = -exponent }
            }
            // Trailing zeros leave the coefficient; `leading` counts the zeros before
            // the first significant digit.
            var trailing = 0
            if coefficient != 0 {
                while coefficient % 10 == 0 { coefficient /= 10; trailing += 1 }
            }
            let adjusted = exponent - fractional
            self.end = index; self.negative = negative; self.coefficient = coefficient
            count = index - start; self.digitCount = digitCount; self.exponentRun = exponentRun
            self.exponent = exponent; self.adjusted = adjusted
            if coefficient == 0 { kept = 1; normalized = 0 }
            else { kept = digitCount - trailing - leading; normalized = adjusted + trailing }
        }
        /// Checks every ceiling `parseStorage` checks, with room to spare, and charges
        /// its totals and peak in bulk; nil when the token must take `parseStorage`.
        @inline(__always)
        package func charge(meter: inout JSONWorkMeter) throws -> Storage? {
            let exponentLimit = meter.ceiling(.absoluteExponent)
            let retainedPeak = UInt64(2 * count + digitCount + kept)
            guard UInt64(count) <= meter.ceiling(.numberTokenBytes), UInt64(digitCount) <= meter.ceiling(.numberDigits),
                  UInt64(exponent.magnitude) <= exponentLimit, UInt64(adjusted.magnitude) <= exponentLimit,
                  UInt64(normalized.magnitude) <= exponentLimit,
                  retainedPeak <= JSONBufferHeadroom.of(meter, .retainedBytes) else { return nil }
            try meter.work(UInt64(2 * count + 2 * digitCount + exponentRun), subsystem: .numericWorkUnits)
            try meter.retain(retainedPeak)
            try meter.release(UInt64(count + digitCount))
            if coefficient == 0 { return .small(.zero) }
            return .small(.init(negative: negative, coefficient: coefficient, exponent: Int64(normalized)))
        }
    }
    /// Checks one token and charges it exactly as `parse` does, without keeping the lexeme.
    package static func parseStorage<C: Collection>(_ bytes: C, meter: inout JSONWorkMeter) throws -> Storage where C.Element == UInt8 {
        // Runs are charged in bulk. Per-byte ceilings (numberTokenBytes, numberDigits,
        // retainedBytes) still fail at the same byte with the same attempted usage, so
        // a run is first charged up to the ceiling and then one unit past it.
        // The first pass checks the grammar and charges; the second builds the value
        // from the digit runs without copying the token.
        let count = bytes.count
        try meter.work(UInt64(count), subsystem: .numericWorkUnits)
        try chargeRun(.numberTokenBytes, 0, count, meter: &meter)
        func invalid() -> JSONFailure { .init(.syntax, code: .invalidNumber) }
        guard count > 0 else { throw invalid() }
        var index = bytes.startIndex
        let negative = bytes[index] == 45
        if negative { bytes.formIndex(after: &index) }
        guard index < bytes.endIndex else { throw invalid() }
        var digitCount = 0
        /// Scans the digit run starting at `index`; returns its bounds.
        func scanRun(meter: inout JSONWorkMeter) throws -> Range<C.Index> {
            let start = index
            var run = 0
            while index < bytes.endIndex && (48...57).contains(bytes[index]) { bytes.formIndex(after: &index); run += 1 }
            guard run > 0 else { return start..<start }
            try meter.work(UInt64(run), subsystem: .numericWorkUnits)
            try chargeRun(.numberDigits, digitCount, run, meter: &meter)
            digitCount += run
            return start..<index
        }
        let integral: Range<C.Index>
        if bytes[index] == 48 {
            try meter.work(subsystem: .numericWorkUnits); try chargeRun(.numberDigits, 0, 1, meter: &meter)
            let start = index; bytes.formIndex(after: &index); digitCount = 1
            integral = start..<index
        } else {
            guard (49...57).contains(bytes[index]) else { throw invalid() }
            integral = try scanRun(meter: &meter)
        }
        var fraction = index..<index
        var fractional: Int64 = 0
        if index < bytes.endIndex && bytes[index] == 46 {
            bytes.formIndex(after: &index)
            fraction = try scanRun(meter: &meter)
            guard !fraction.isEmpty else { throw invalid() }
            fractional = Int64(bytes.distance(from: fraction.lowerBound, to: fraction.upperBound))
        }
        var exponent: Int64 = 0
        if index < bytes.endIndex && (bytes[index] == 101 || bytes[index] == 69) {
            bytes.formIndex(after: &index)
            var minus = false
            if index < bytes.endIndex && (bytes[index] == 43 || bytes[index] == 45) {
                minus = bytes[index] == 45; bytes.formIndex(after: &index)
            }
            var run = 0
            var magnitude: UInt64 = 0
            while index < bytes.endIndex && (48...57).contains(bytes[index]) {
                let (scaled, overflow) = magnitude.multipliedReportingOverflow(by: 10)
                guard !overflow else { throw JSONFailure(.resource, code: .counterOverflow,
                    resource: .init(domain: meter.domain, metric: .absoluteExponent,
                        limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
                magnitude = try meter.adding(.absoluteExponent, scaled, UInt64(bytes[index] - 48))
                bytes.formIndex(after: &index); run += 1
            }
            try meter.work(UInt64(run), subsystem: .numericWorkUnits)
            guard run > 0 else { throw invalid() }
            exponent = minus ? -Int64(magnitude) : Int64(magnitude)
        }
        guard index == bytes.endIndex else { throw invalid() }
        let (adjusted, exponentOverflow) = exponent.subtractingReportingOverflow(fractional)
        guard !exponentOverflow else { throw JSONFailure(.resource, code: .counterOverflow,
            resource: .init(domain: meter.domain, metric: .absoluteExponent, limit: meter.limits[.absoluteExponent], attemptedUsage: nil, overflow: true)) }
        exponent = adjusted
        try meter.require(.absoluteExponent, exponent.magnitude)
        // One pass over the digits: leading zeros, the last nonzero digit, and the
        // coefficient while it fits 19 digits.
        var position = 0, first = -1, last = -1
        var coefficient: UInt64 = 0, pendingZeros = 0
        for run in [integral, fraction] {
            for byte in bytes[run] {
                let digit = byte &- 48
                if digit != 0 {
                    if first < 0 { first = position }
                    if position - first < 19 {
                        for _ in 0..<pendingZeros { coefficient &*= 10 }
                        coefficient = coefficient &* 10 &+ UInt64(digit)
                    }
                    pendingZeros = 0; last = position
                } else if first >= 0 { pendingZeros += 1 }
                position += 1
            }
        }
        let leading = first < 0 ? digitCount : first
        try meter.work(UInt64(leading), subsystem: .numericWorkUnits)
        let storage: Storage
        if first < 0 { try meter.retain(1); storage = .small(.zero) }
        else {
            let trailing = digitCount - 1 - last
            try meter.work(UInt64(trailing), subsystem: .numericWorkUnits)
            let (next, overflow) = exponent.addingReportingOverflow(Int64(trailing))
            guard !overflow else { throw invalid() }; exponent = next
            try meter.require(.absoluteExponent, exponent.magnitude)
            let kept = last - first + 1
            try meter.work(UInt64(kept), subsystem: .numericWorkUnits); try retainRun(UInt64(kept), meter: &meter)
            if kept <= 19 {
                storage = .small(.init(negative: negative, coefficient: coefficient, exponent: exponent))
            } else {
                var digits: [UInt8] = []
                digits.reserveCapacity(kept)
                position = 0
                for run in [integral, fraction] {
                    for byte in bytes[run] {
                        if position >= first && position <= last { digits.append(byte &- 48) }
                        position += 1
                    }
                }
                storage = .decimal(.init(negative: negative, digits: digits, exponent: exponent))
            }
        }
        try meter.work(UInt64(count), subsystem: .numericWorkUnits); try retainRun(UInt64(count), meter: &meter)
        try meter.release(UInt64(count) + UInt64(digitCount))
        return storage
    }
    package init(storage: Storage, lexeme: String?, floatingPoint: Bool = false) {
        self.storage = storage; self.lexeme = Self.marked(lexeme, floatingPoint)
    }
    /// The shape of a short well-formed token, found in one forward pass.
    private struct ShortScan {
        var count = 0, negative = false, integralRun = 0, fractionRun = 0
        var exponentDigits = 0, exponentMinus = false
        var exponentValues: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0)
        var coefficient: UInt64 = 0, first = -1, last = -1
        var digitCount: Int { integralRun + fractionRun }
        func exponentDigit(_ index: Int) -> UInt8 {
            index == 0 ? exponentValues.0 : index == 1 ? exponentValues.1 : index == 2 ? exponentValues.2 : exponentValues.3
        }
        var exponentMagnitude: Int64 {
            var magnitude: Int64 = 0
            for index in 0..<exponentDigits { magnitude = magnitude * 10 + Int64(exponentDigit(index)) }
            return magnitude
        }
        /// The inline value; the exponent is at most 4 digits, so nothing overflows.
        var storage: Storage {
            guard first >= 0 else { return .small(.zero) }
            let trailing = digitCount - 1 - last
            let exponent = (exponentMinus ? -exponentMagnitude : exponentMagnitude) - Int64(fractionRun) + Int64(trailing)
            return .small(.init(negative: negative, coefficient: coefficient, exponent: exponent))
        }
    }
    /// Scans a token of at most 19 significant digits and a 4-digit exponent; nil for anything else.
    private static func scanShort(_ text: String) -> ShortScan? {
        var scan = ShortScan()
        var pendingZeros = 0, position = 0
        // 0 sign/integral start, 1 integral, 2 after leading zero, 3 fraction start,
        // 4 fraction, 5 exponent sign, 6 exponent start, 7 exponent digits.
        var state = 0
        for byte in text.utf8 {
            scan.count += 1
            let isDigit = byte &- 48 < 10
            switch state {
            case 0 where byte == 45 && scan.count == 1: scan.negative = true; continue
            case 0 where byte == 48: scan.integralRun = 1; state = 2
            case 0 where isDigit: scan.integralRun = 1; state = 1
            case 1 where isDigit: scan.integralRun += 1
            case 1, 2:
                if byte == 46 { state = 3; continue }
                if byte == 101 || byte == 69 { state = 5; continue }
                return nil
            case 3 where isDigit, 4 where isDigit: scan.fractionRun += 1; state = 4
            case 4 where byte == 101 || byte == 69: state = 5; continue
            case 5 where byte == 43 || byte == 45: scan.exponentMinus = byte == 45; state = 6; continue
            case 5 where isDigit, 6 where isDigit, 7 where isDigit:
                switch scan.exponentDigits {
                case 0: scan.exponentValues.0 = byte &- 48
                case 1: scan.exponentValues.1 = byte &- 48
                case 2: scan.exponentValues.2 = byte &- 48
                case 3: scan.exponentValues.3 = byte &- 48
                default: return nil
                }
                scan.exponentDigits += 1; state = 7; continue
            default: return nil
            }
            // A coefficient digit.
            let digit = byte &- 48
            if digit != 0 {
                if scan.first < 0 { scan.first = position }
                if position - scan.first < SmallDecimal.maxDigits {
                    for _ in 0..<pendingZeros { scan.coefficient &*= 10 }
                    scan.coefficient = scan.coefficient &* 10 &+ UInt64(digit)
                }
                pendingZeros = 0; scan.last = position
            } else if scan.first >= 0 { pendingZeros += 1 }
            position += 1
        }
        guard state == 1 || state == 2 || state == 4 || state == 7,
              scan.first < 0 || scan.last - scan.first < SmallDecimal.maxDigits else { return nil }
        return scan
    }
    /// Parses a String token in one forward pass over its UTF-8 and keeps the String as
    /// the lexeme. Charges and failures are those of the generic parse; any token
    /// outside the short well-formed shape goes to the generic parse.
    package static func parse(_ text: String, meter: inout JSONWorkMeter) throws -> Self {
        guard let scan = scanShort(text) else { return try parse(text.utf8, meter: &meter) }
        // The generic parse's charges, in its order.
        let count = scan.count, digitCount = scan.digitCount
        try meter.work(UInt64(count), subsystem: .numericWorkUnits)
        try chargeRun(.numberTokenBytes, 0, count, meter: &meter)
        // A leading "0" is a run of one, charged like any other run.
        try meter.work(UInt64(scan.integralRun), subsystem: .numericWorkUnits)
        try chargeRun(.numberDigits, 0, scan.integralRun, meter: &meter)
        if scan.fractionRun > 0 {
            try meter.work(UInt64(scan.fractionRun), subsystem: .numericWorkUnits)
            try chargeRun(.numberDigits, scan.integralRun, scan.fractionRun, meter: &meter)
        }
        var exponent: Int64 = 0
        if scan.exponentDigits > 0 {
            var magnitude: UInt64 = 0
            for index in 0..<scan.exponentDigits {
                magnitude = try meter.adding(.absoluteExponent, magnitude * 10, UInt64(scan.exponentDigit(index)))
            }
            try meter.work(UInt64(scan.exponentDigits), subsystem: .numericWorkUnits)
            exponent = scan.exponentMinus ? -Int64(magnitude) : Int64(magnitude)
        }
        exponent -= Int64(scan.fractionRun)
        try meter.require(.absoluteExponent, exponent.magnitude)
        let leading = scan.first < 0 ? digitCount : scan.first
        try meter.work(UInt64(leading), subsystem: .numericWorkUnits)
        if scan.first < 0 { try meter.retain(1) }
        else {
            let trailing = digitCount - 1 - scan.last
            try meter.work(UInt64(trailing), subsystem: .numericWorkUnits)
            exponent += Int64(trailing)
            try meter.require(.absoluteExponent, exponent.magnitude)
            let kept = scan.last - scan.first + 1
            try meter.work(UInt64(kept), subsystem: .numericWorkUnits); try retainRun(UInt64(kept), meter: &meter)
        }
        try meter.work(UInt64(count), subsystem: .numericWorkUnits); try retainRun(UInt64(count), meter: &meter)
        try meter.release(UInt64(count) + UInt64(digitCount))
        return Self(storage: scan.storage, lexeme: text)
    }
    /// Builds a number from text the library produced itself (Swift's shortest
    /// floating-point spelling), leaving every charge to the admission that follows.
    /// Text outside the short shape takes the metered parse.
    package static func unadmitted(_ text: String, meter: inout JSONWorkMeter) throws -> Self {
        guard let scan = scanShort(text) else { return try parse(text.utf8, meter: &meter) }
        return Self(storage: scan.storage, lexeme: text)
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
    public var isZero: Bool {
        if case .small(let value) = storage { return value.coefficient == 0 }
        return components.isZero
    }
    /// Whether the normalized mathematical value is strictly negative.
    public var isNegative: Bool {
        if case .small(let value) = storage { return value.negative }
        return components.negative
    }
    /// Whether the exact decimal has no fractional mathematical part.
    public var isInteger: Bool {
        if case .small(let value) = storage { return value.coefficient == 0 || value.exponent >= 0 }
        return isZero || components.exponent >= 0
    }
    /// Compares semantic identity without a throwing work budget.
    ///
    /// - Parameters:
    ///   - lhs: The left value.
    ///   - rhs: The right value.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs.storage, rhs.storage) {
        case (.small(let a), .small(let b)): return a == b
        case (.decimal(let a), .decimal(let b)): return a == b
        default: return lhs.components == rhs.components
        }
    }
    /// Hashes semantic identity; the randomized result is not a persistent digest.
    ///
    /// This protocol operation has no throwing work budget.
    ///
    /// - Parameters:
    ///   - hasher: The caller's randomized Swift hasher.
    public func hash(into hasher: inout Hasher) {
        // Equal values share a storage case (see `Storage`), except components that
        // were constructed unnormalized, which compare equal only to themselves.
        switch storage {
        case .small(let value): hasher.combine(value)
        case .decimal(let value): hasher.combine(value)
        }
    }
}

extension JSONNumber: ExpressibleByIntegerLiteral {
    /// Constructs a trusted literal value without a resource budget; bounded operations admit it later.
    ///
    /// - Parameters:
    ///   - value: The value supplied by the caller.
    public init(integerLiteral value: Int64) { self.init(integer: value) }
}
