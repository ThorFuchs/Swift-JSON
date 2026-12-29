// SPDX-License-Identifier: Apache-2.0
// Original implementation of the item heads of RFC 8949, section 3.
import JSON

/// The eight major types.
enum CBORMajor: UInt8 {
    case unsigned = 0, negative, bytes, text, array, map, tag, simple
}
/// Binary16 and binary32 forms of a binary64 value, by bits, so NaN payloads survive.
enum CBORFloat {
    static func double(half bits: UInt16) -> Double {
        let sign = UInt64(bits >> 15) << 63, exponent = UInt64(bits >> 10) & 0x1F, fraction = UInt64(bits) & 0x3FF
        switch exponent {
        case 0:
            let magnitude = Double(fraction) * 0x1p-24
            return sign == 0 ? magnitude : -magnitude
        case 31: return Double(bitPattern: sign | 0x7FF << 52 | fraction << 42)
        default: return Double(bitPattern: sign | (exponent + 1008) << 52 | fraction << 42)
        }
    }
    static func double(single bits: UInt32) -> Double {
        let value = Float(bitPattern: bits)
        guard value.isNaN else { return Double(value) }
        return Double(bitPattern: UInt64(bits >> 31) << 63 | 0x7FF << 52 | UInt64(bits & 0x7F_FFFF) << 29)
    }
    /// The binary32 form when it holds exactly the same value.
    static func single(_ value: Double) -> UInt32? {
        let bits = value.bitPattern
        if value.isNaN {
            guard bits & 0x1FFF_FFFF == 0 else { return nil }
            return UInt32(bits >> 63) << 31 | 0xFF << 23 | UInt32(truncatingIfNeeded: bits >> 29) & 0x7F_FFFF
        }
        let single = Float(value)
        return Double(single) == value ? single.bitPattern : nil
    }
    /// The binary16 form when it holds exactly the same value as this binary32 value.
    static func half(_ single: UInt32) -> UInt16? {
        let sign = UInt16(single >> 31) << 15, exponent = Int(single >> 23) & 0xFF, fraction = single & 0x7F_FFFF
        switch exponent {
        case 0: return fraction == 0 ? sign : nil
        case 255: return fraction & 0x1FFF == 0 ? sign | 0x7C00 | UInt16(fraction >> 13) : nil
        case 113...142: return fraction & 0x1FFF == 0 ? sign | UInt16(exponent - 112) << 10 | UInt16(fraction >> 13) : nil
        case 103...112:
            // A subnormal binary16 value is a multiple of 2^-24.
            let shift = UInt32(126 - exponent), significand = fraction | 0x80_0000
            return significand & (1 << shift - 1) == 0 ? sign | UInt16(significand >> shift) : nil
        default: return nil
        }
    }
}
