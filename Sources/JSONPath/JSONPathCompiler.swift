// SPDX-License-Identifier: Apache-2.0
import JSON

// Q01.1: internal grammar and immutable plan only. No public query API yet.
package enum JSONPathSelector: Sendable, Equatable {
    case name(JSONKey)
    case index(Int64)
    case wildcard
    case slice(start: Int64?, end: Int64?, step: Int64?)
}

package struct JSONPathSegment: Sendable, Equatable {
    package let descendant: Bool
    package let selectors: [JSONPathSelector]
}

package struct JSONPathPlan: Sendable, Equatable {
    package let segments: [JSONPathSegment]
    fileprivate init(segments: [JSONPathSegment]) { self.segments = segments }
}

package struct JSONPathSyntaxFailure: Error, Sendable, Equatable {
    package enum Reason: Sendable, Equatable {
        case invalidSyntax, integerOutOfRange, unsupportedFilter
    }
    package let reason: Reason
    package let byteOffset: UInt64
}

package enum JSONPathCompiler {
    package static func compile(_ query: String, limits: JSONLimits = .balanced)
        throws -> JSONOperationReport<JSONPathPlan> {
        try Task.checkCancellation()
        try limits.validate()
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        var source: [UInt8] = []
        for byte in query.utf8 {
            try meter.work(subsystem: .compileWorkUnits)
            try meter.require(.inputBytes, UInt64(source.count) + 1)
            try meter.retain(1)
            source.append(byte)
        }
        var parser = Parser(source: source, meter: meter)
        return try parser.compile()
    }

    private struct Parser: ~Copyable {
        let source: [UInt8]
        var meter: JSONWorkMeter
        var offset = 0
        var peek: UInt8? { offset < source.count ? source[offset] : nil }

        func failure(_ reason: JSONPathSyntaxFailure.Reason = .invalidSyntax) -> JSONPathSyntaxFailure {
            .init(reason: reason, byteOffset: UInt64(offset))
        }

        mutating func next() throws -> UInt8 {
            guard let byte = peek else { throw failure() }
            try meter.work(subsystem: .compileWorkUnits)
            offset += 1
            return byte
        }

        mutating func take(_ byte: UInt8) throws -> Bool {
            guard peek == byte else { return false }
            _ = try next(); return true
        }

        mutating func expect(_ byte: UInt8) throws {
            guard try take(byte) else { throw failure() }
        }

        mutating func spaces() throws {
            while let byte = peek, byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                _ = try next()
            }
        }

        // The core meter owns both scratch and plan. Charge each retained plan
        // slot or decoded key once against the additional compiled-plan ceiling.
        mutating func retainPlan(_ bytes: UInt64) throws {
            try meter.charge(.compiledPlanBytes, bytes)
            try meter.retain(bytes)
        }

        mutating func compile() throws -> JSONOperationReport<JSONPathPlan> {
            try expect(36) // $
            var segments: [JSONPathSegment] = []
            try retainPlan(JSONLogicalWeights.frame)
            while peek != nil {
                try spaces()
                let descendant: Bool
                var selectors: [JSONPathSelector] = []
                if try take(46) { // . or ..
                    descendant = try take(46)
                    if descendant, peek == 91 {
                        selectors = try bracket()
                    } else {
                        let selector: JSONPathSelector
                        if try take(42) { selector = .wildcard }
                        else { selector = .name(try shorthand()) }
                        try retainPlan(JSONLogicalWeights.node)
                        selectors.append(selector)
                    }
                } else if peek == 91 {
                    descendant = false
                    selectors = try bracket()
                } else { throw failure() }
                try retainPlan(JSONLogicalWeights.frame)
                segments.append(.init(descendant: descendant, selectors: selectors))
            }
            try meter.checkpoint()
            try meter.release(UInt64(source.count))
            return .init(result: .init(segments: segments), statistics: meter.statistics())
        }

        mutating func bracket() throws -> [JSONPathSelector] {
            try expect(91); try spaces()
            var selectors: [JSONPathSelector] = []
            while true {
                let selection = try selector()
                try retainPlan(JSONLogicalWeights.node)
                selectors.append(selection)
                try spaces()
                if try take(93) { return selectors }
                try expect(44); try spaces()
            }
        }

        mutating func selector() throws -> JSONPathSelector {
            switch peek {
            case 34, 39: return .name(try quoted())
            case 42: _ = try next(); return .wildcard
            case 63: throw failure(.unsupportedFilter)
            default:
                let start = try optionalInteger()
                try spaces()
                guard try take(58) else {
                    guard let start else { throw failure() }
                    return .index(start)
                }
                try spaces()
                let end = try optionalInteger()
                try spaces()
                var step: Int64?
                if try take(58) { try spaces(); step = try optionalInteger() }
                return .slice(start: start, end: end, step: step)
            }
        }

        static func digit(_ b: UInt8) -> Bool { (48...57).contains(b) }
        static func firstName(_ b: UInt8) -> Bool {
            (65...90).contains(b) || (97...122).contains(b) || b == 95 || b >= 128
        }

        mutating func optionalInteger() throws -> Int64? {
            guard let first = peek, first == 45 || Self.digit(first) else { return nil }
            let start = offset
            let negative = try take(45)
            guard let initial = peek, Self.digit(initial) else { throw failure() }
            if initial == 48 {
                _ = try next()
                try meter.require(.numberDigits, 1)
                try meter.require(.numberTokenBytes, UInt64(offset - start))
                guard !negative, peek.map(Self.digit) != true else { throw failure() }
                return 0
            }
            let bound: Int64 = 9_007_199_254_740_991
            var value: Int64 = 0
            var digits: UInt64 = 0
            while let byte = peek, Self.digit(byte) {
                _ = try next(); digits += 1
                try meter.require(.numberDigits, digits)
                try meter.require(.numberTokenBytes, UInt64(offset - start))
                let d = Int64(byte - 48)
                guard value <= (bound - d) / 10 else { throw failure(.integerOutOfRange) }
                value = value * 10 + d
            }
            return negative ? -value : value
        }

        mutating func append(_ byte: UInt8, to bytes: inout [UInt8]) throws {
            try meter.work(subsystem: .compileWorkUnits)
            try meter.require(.keyBytes, UInt64(bytes.count) + 1)
            try meter.charge(.aggregateTextBytes)
            try meter.retain(1)
            bytes.append(byte)
        }

        mutating func key(_ bytes: [UInt8]) throws -> JSONKey {
            // Scratch and the decoded retained representation coexist here.
            try retainPlan(UInt64(bytes.count))
            for _ in bytes { try meter.work(subsystem: .compileWorkUnits) }
            // Input comes from a Swift String; raw UTF-8 is valid and escapes
            // below introduce only complete Unicode scalar encodings.
            let result = try JSONKey(String(decoding: bytes, as: UTF8.self),
                                     meter: &meter, subsystem: .compileWorkUnits)
            try meter.release(UInt64(bytes.count))
            return result
        }

        mutating func shorthand() throws -> JSONKey {
            guard let byte = peek, Self.firstName(byte) else { throw failure() }
            var bytes: [UInt8] = []
            while let byte = peek, Self.firstName(byte) || Self.digit(byte) {
                let admitted = try next()
                try append(admitted, to: &bytes)
            }
            return try key(bytes)
        }

        mutating func hex4() throws -> UInt32 {
            var result: UInt32 = 0
            for _ in 0..<4 {
                let byte = try next()
                let value: UInt8
                switch byte {
                case 48...57: value = byte - 48
                case 65...70: value = byte - 55
                case 97...102: value = byte - 87
                default: throw failure()
                }
                result = result * 16 + UInt32(value)
            }
            return result
        }

        mutating func unicodeEscape(into bytes: inout [UInt8]) throws {
            var value = try hex4()
            if (0xD800...0xDBFF).contains(value) {
                try expect(92); try expect(117)
                let low = try hex4()
                guard (0xDC00...0xDFFF).contains(low) else { throw failure() }
                value = 0x10000 + (value - 0xD800) * 1024 + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(value) else { throw failure() }
            for byte in String(scalar).utf8 { try append(byte, to: &bytes) }
        }

        mutating func quoted() throws -> JSONKey {
            let quote = try next()
            var bytes: [UInt8] = []
            while let byte = peek {
                _ = try next()
                if byte == quote { return try key(bytes) }
                guard byte >= 32 else { throw failure() }
                if byte != 92 { try append(byte, to: &bytes); continue }
                let escape = try next()
                switch escape {
                case quote, 92, 47: try append(escape, to: &bytes)
                case 98: try append(8, to: &bytes)
                case 102: try append(12, to: &bytes)
                case 110: try append(10, to: &bytes)
                case 114: try append(13, to: &bytes)
                case 116: try append(9, to: &bytes)
                case 117: try unicodeEscape(into: &bytes)
                default: throw failure()
                }
            }
            throw failure()
        }
    }
}
