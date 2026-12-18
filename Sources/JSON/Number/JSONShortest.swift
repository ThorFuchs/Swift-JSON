// SPDX-License-Identifier: Apache-2.0
// Shortest decimal for a binary64 value, after R. Giulietti, "The Schubfach way to
// render doubles" (2020): the paper's algorithm and table definition
// (Scripts/generate_shortest_table.py), implemented here like the Eisel-Lemire parser.
extension SmallDecimal {
    /// The shortest decimal that rounds to `value`, closest to it on ties of length
    /// and even on exact ties; nil for infinities, NaN and subnormals with fewer than
    /// three significant digits (callers spell those with `description`). Equal to the digits of
    /// Swift's `description`, without building text.
    package init?(shortest value: Double) {
        guard value.isFinite else { return nil }
        let bits = value.bitPattern
        let negative = bits >> 63 != 0
        let fraction = bits & ((1 << 52) - 1)
        let biased = Int((bits >> 52) & 0x7ff)
        let digits: (UInt64, Int)
        if biased != 0 {
            let c = (1 << 52) | fraction
            let mq = 1075 - biased
            // Integers below 2^53 are their own shortest spelling.
            if mq > 0 && mq < 53 && (c >> UInt64(mq)) << UInt64(mq) == c { digits = (c >> UInt64(mq), 0) }
            else { guard let found = Self.schubfach(q: -mq, c: c, dk: 0) else { return nil }; digits = found }
        } else if fraction != 0 {
            // Subnormals with only a few significant bits can have a shorter spelling
            // than the algorithm's two-digit minimum; those take the caller's text path.
            guard let found = Self.schubfach(q: -1074, c: fraction, dk: 0) else { return nil }
            digits = found
        } else {
            self = .zero; return
        }
        // Normalize: no trailing zero digit in the coefficient.
        var (coefficient, exponent) = digits
        while coefficient % 10 == 0 { coefficient /= 10; exponent += 1 }
        self.init(negative: negative, coefficient: coefficient, exponent: Int64(exponent))
    }

    // The magic constants exceed Int32, so the products are computed in Int64:
    // Int is 32 bits on watchOS arm64_32.
    @inline(__always) private static func floorLog10Pow2(_ q: Int) -> Int { Int((Int64(q) &* 661_971_961_083) >> 41) }
    @inline(__always) private static func floorLog10ThreeQuartersPow2(_ q: Int) -> Int { Int((Int64(q) &* 661_971_961_083 &- 274_743_187_321) >> 41) }
    @inline(__always) private static func floorLog2Pow10(_ e: Int) -> Int { Int((Int64(e) &* 913_124_641_741) >> 38) }

    /// Rounds `g * cp / 2^127` to odd.
    @inline(__always) private static func roundToOdd(_ g1: UInt64, _ g0: UInt64, _ cp: UInt64) -> UInt64 {
        let x1 = g0.multipliedFullWidth(by: cp).high
        let y = g1.multipliedFullWidth(by: cp)
        let z = (y.low >> 1) &+ x1
        let vbp = y.high &+ (z >> 63)
        let mask: UInt64 = (1 << 63) - 1
        return vbp | (((z & mask) &+ mask) >> 63)
    }

    /// The decimal (f, e) with f * 10^e the shortest closest value for c * 2^q; nil when
    /// fewer than three digits come out, where a shorter spelling may exist.
    private static func schubfach(q: Int, c: UInt64, dk: Int) -> (UInt64, Int)? {
        let out: UInt64 = c & 1
        let cb = c << 2, cbr = cb + 2
        let cbl: UInt64, k: Int
        if c != 1 << 52 || q == -1074 { cbl = cb - 2; k = floorLog10Pow2(q) }
        else { cbl = cb - 1; k = floorLog10ThreeQuartersPow2(q) }
        let h = UInt64(q + floorLog2Pow10(-k) + 2)
        let row = (k - JSONNumberTables.shortestMinK) * 2
        let g1 = JSONNumberTables.shortestG[row], g0 = JSONNumberTables.shortestG[row + 1]
        let vb = roundToOdd(g1, g0, cb << h)
        let vbl = roundToOdd(g1, g0, cbl << h)
        let vbr = roundToOdd(g1, g0, cbr << h)
        let s = vb >> 2
        if s >= 100 {
            let sp10 = s / 10 * 10, tp10 = sp10 + 10
            let upin = vbl + out <= sp10 << 2
            let wpin = (tp10 << 2) + out <= vbr
            if upin != wpin { return (upin ? sp10 : tp10, k) }
        }
        guard s >= 100 else { return nil }
        let t = s + 1
        let uin = vbl + out <= s << 2
        let win = (t << 2) + out <= vbr
        if uin != win { return (uin ? s : t, k + dk) }
        let doubled = (s + t) << 1
        let pick = vb < doubled || (vb == doubled && s & 1 == 0)
        return (pick ? s : t, k + dk)
    }
}
