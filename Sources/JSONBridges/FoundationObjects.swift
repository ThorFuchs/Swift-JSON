// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON

public extension JSON {
    /// Converts a Foundation object graph, as `JSONSerialization` produces it, into an exact JSON value.
    ///
    /// Accepted values are `NSNull`, `Bool`, `String`, Swift integers and floating-point
    /// numbers, `Decimal`, `NSNumber` (including `NSDecimalNumber`), arrays of accepted values
    /// and dictionaries with `String` keys. Dictionaries have no order, so object members are
    /// sorted by key to make the result deterministic. Booleans stay booleans: an `NSNumber`
    /// is a boolean only when Foundation created it from a `Bool`.
    ///
    /// The result is admitted under `limits` like parsed input: depth, node, member, string
    /// and number capacities apply, and a cyclic container graph fails at the depth limit.
    /// - Parameters:
    ///   - foundationObject: The object graph to convert.
    ///   - limits: Finite capacities for the converted value.
    /// - Throws: ``JSONFailure`` for an unsupported value (code ``JSONFailure/Code/wrongKind``),
    ///   a non-finite number, an exceeded limit or cancellation.
    init(foundationObject: Any, limits: JSONLimits = .balanced) throws {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        let value = try JSONFoundationObjects.value(foundationObject, depth: 0, meter: &meter)
        try JSONAdmission.value(value, meter: &meter)
        self = value
    }

    /// Converts this value into the Foundation object graph `JSONSerialization` works with.
    ///
    /// Objects become `[String: Any]` and arrays `[Any]`; `null` becomes `NSNull`. A number
    /// becomes `Int` when it is an integer in `Int`'s range, `UInt64` above that, `Double`
    /// when binary64 holds it exactly, and `Decimal` when Foundation's decimal holds it
    /// exactly. Any other number becomes the nearest `Double`. Duplicate keys cannot occur
    /// because JSON values never hold them.
    /// - Parameter limits: Finite capacities for the number conversions.
    /// - Returns: A graph that `JSONSerialization.data(withJSONObject:)` accepts.
    /// - Throws: A resource failure or cancellation from a number conversion.
    func foundationObject(limits: JSONLimits = .balanced) throws -> Any {
        switch self {
        case .null: return NSNull()
        case .boolean(let value): return value
        case .string(let value): return value
        case .number(let number): return try JSONFoundationObjects.object(number, limits: limits)
        case .array(let values):
            var result: [Any] = []
            result.reserveCapacity(values.count)
            for value in values { result.append(try value.foundationObject(limits: limits)) }
            return result
        case .object(let object):
            var result: [String: Any] = [:]
            result.reserveCapacity(object.count)
            for member in object.members { result[member.key.string] = try member.value.foundationObject(limits: limits) }
            return result
        }
    }
}

private enum JSONFoundationObjects {
    static func value(_ any: Any, depth: UInt64, meter: inout JSONWorkMeter) throws -> JSON {
        try meter.work()
        if any is NSNull { return .null }
        // Native Swift values first: bridging would turn them into NSNumber and lose Bool-ness.
        switch any {
        case let value as Bool where type(of: any) == Bool.self: return .boolean(value)
        case let value as String: return .string(value)
        case let value as Int where type(of: any) == Int.self: return .number(JSONNumber(integer: value))
        case let value as Int64 where type(of: any) == Int64.self: return .number(JSONNumber(integer: value))
        case let value as Int32 where type(of: any) == Int32.self: return .number(JSONNumber(integer: value))
        case let value as Int16 where type(of: any) == Int16.self: return .number(JSONNumber(integer: value))
        case let value as Int8 where type(of: any) == Int8.self: return .number(JSONNumber(integer: value))
        case let value as UInt where type(of: any) == UInt.self: return .number(JSONNumber(integer: value))
        case let value as UInt64 where type(of: any) == UInt64.self: return .number(JSONNumber(integer: value))
        case let value as UInt32 where type(of: any) == UInt32.self: return .number(JSONNumber(integer: value))
        case let value as UInt16 where type(of: any) == UInt16.self: return .number(JSONNumber(integer: value))
        case let value as UInt8 where type(of: any) == UInt8.self: return .number(JSONNumber(integer: value))
        case let value as Double where type(of: any) == Double.self: return .number(try JSONNumber.fromFiniteDouble(value, limits: meter.limits))
        case let value as Float where type(of: any) == Float.self:
            // Float's own shortest text, not the widened Double's (0.1 stays 0.1).
            guard value.isFinite else { throw nonFinite }
            return .number(try JSONNumber(parsing: value.description, limits: meter.limits))
        case let value as Decimal where type(of: any) == Decimal.self: return .number(try decimal(value, meter: meter))
        default: break
        }
        if let number = any as? NSDecimalNumber { return .number(try decimal(number.decimalValue, meter: meter)) }
        if let number = any as? NSNumber { return try self.number(number, meter: meter) }
        if let values = any as? [Any] {
            let depth = try meter.adding(.maxDepth, depth, 1)
            var result: [JSON] = []
            result.reserveCapacity(values.count)
            for value in values { result.append(try self.value(value, depth: depth, meter: &meter)) }
            return .array(result)
        }
        if let dictionary = any as? [String: Any] {
            let depth = try meter.adding(.maxDepth, depth, 1)
            var members: [JSONMember] = []
            members.reserveCapacity(dictionary.count)
            for key in dictionary.keys.sorted() {
                members.append(JSONMember(key, value: try self.value(dictionary[key]!, depth: depth, meter: &meter)))
            }
            return .object(try JSONObject(members: members, limits: meter.limits))
        }
        throw JSONFailure(.typeMismatch, code: .wrongKind)
    }

    static func object(_ number: JSONNumber, limits: JSONLimits) throws -> Any {
        if number.isInteger {
            if let value = try? number.integer(as: Int.self, limits: limits) { return value }
            if let value = try? number.integer(as: UInt64.self, limits: limits) { return value }
        }
        if let value = try? number.doubleValue(policy: .exact, limits: limits) { return value }
        if let value = try? number.decimalValue(policy: .exact, limits: limits) { return value }
        return try number.doubleValue(policy: .rounded, limits: limits)
    }

    private static var nonFinite: JSONFailure { JSONFailure(.conversion, code: .invalidNumber) }

    private static func number(_ number: NSNumber, meter: borrowing JSONWorkMeter) throws -> JSON {
        if isBoolean(number) { return .boolean(number.boolValue) }
        // objCType points at a NUL-terminated type code owned by the number for its lifetime.
        switch UInt8(bitPattern: unsafe number.objCType.pointee) {
        case UInt8(ascii: "f"), UInt8(ascii: "d"):
            let value = number.doubleValue
            guard value.isFinite else { throw nonFinite }
            return .number(try JSONNumber.fromFiniteDouble(value, limits: meter.limits))
        case UInt8(ascii: "Q"), UInt8(ascii: "L"), UInt8(ascii: "I"), UInt8(ascii: "S"), UInt8(ascii: "C"):
            return .number(JSONNumber(integer: number.uint64Value))
        default:
            return .number(JSONNumber(integer: number.int64Value))
        }
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        #if canImport(Darwin)
        return CFGetTypeID(number) == CFBooleanGetTypeID()
        #else
        // swift-corelibs-foundation creates booleans with the C `char` type code.
        return unsafe number.objCType.pointee == CChar(UInt8(ascii: "c"))
        #endif
    }

    private static func decimal(_ value: Decimal, meter: borrowing JSONWorkMeter) throws -> JSONNumber {
        guard !value.isNaN else { throw nonFinite }
        return try JSONNumber(parsing: value.description, limits: meter.limits)
    }
}
