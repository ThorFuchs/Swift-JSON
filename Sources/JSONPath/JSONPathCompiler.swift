// SPDX-License-Identifier: Apache-2.0
import JSON

// Internal query grammar and immutable plan; the public facade never exposes these nodes.
package enum JSONPathSelector: Sendable, Equatable {
    case name(JSONKey)
    case index(Int64)
    case wildcard
    case slice(start: Int64?, end: Int64?, step: Int64?)
    case filter(JSONPathPredicate)
}

package struct JSONPathSegment: Sendable, Equatable {
    package let descendant: Bool
    package let selectors: [JSONPathSelector]
}

package struct JSONPathPlan: Sendable, Equatable {
    package let segments: [JSONPathSegment]
    fileprivate init(segments: [JSONPathSegment]) { self.segments = segments }
}

package typealias JSONPathSyntaxFailure = JSONPathCompilationFailure

extension JSONPathCompiler {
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
        var nesting = 0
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
                segments.append(try segment().segment)
            }
            try meter.checkpoint()
            try meter.release(UInt64(source.count))
            return .init(result: .init(segments: segments), statistics: meter.statistics())
        }

        // The general segment grammar permits internal bracket whitespace.
        // RFC 9535's singular-query grammar is narrower: name/index brackets
        // must be tight. Preserve this lexical fact only while compiling types.
        mutating func segment() throws -> (segment: JSONPathSegment, singular: Bool) {
            let descendant: Bool
            var selectors: [JSONPathSelector] = []
            var singular = false
            if try take(46) {
                descendant = try take(46)
                if descendant, peek == 91 { selectors = try bracket().selectors }
                else {
                    let selector: JSONPathSelector
                    if try take(42) { selector = .wildcard }
                    else { selector = .name(try shorthand()); singular = !descendant }
                    try retainPlan(JSONLogicalWeights.node)
                    selectors.append(selector)
                }
            } else if peek == 91 {
                descendant = false
                let parsed = try bracket()
                selectors = parsed.selectors; singular = parsed.singular
            } else { throw failure() }
            try retainPlan(JSONLogicalWeights.frame)
            return (.init(descendant: descendant, selectors: selectors), singular)
        }

        static func isSpace(_ byte: UInt8) -> Bool {
            byte == 32 || byte == 9 || byte == 10 || byte == 13
        }

        mutating func bracket() throws -> (selectors: [JSONPathSelector], singular: Bool) {
            try expect(91)
            let first = offset
            try spaces()
            var selectors: [JSONPathSelector] = []
            while true {
                let selection = try selector()
                try retainPlan(JSONLogicalWeights.node)
                selectors.append(selection)
                try spaces()
                let close = offset
                if try take(93) {
                    var singular = false
                    if selectors.count == 1 {
                        switch selection {
                        case .name, .index:
                            // Also observes whitespace consumed inside the index
                            // parser while looking for an optional slice colon.
                            try meter.work(2, subsystem: .compileWorkUnits)
                            singular = !Self.isSpace(source[first]) && !Self.isSpace(source[close - 1])
                        default: break
                        }
                    }
                    return (selectors, singular)
                }
                try expect(44); try spaces()
            }
        }

        mutating func selector() throws -> JSONPathSelector {
            switch peek {
            case 34, 39: return .name(try quoted())
            case 42: _ = try next(); return .wildcard
            case 63:
                // Each filter introduces a lexical current-node scope. Count
                // it in the same recursion budget as grouping and functions.
                try enter()
                _ = try next(); try spaces()
                let expression = try logicalOr()
                try leave()
                return .filter(expression)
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

        mutating func append(_ byte: UInt8, to bytes: inout [UInt8], key: Bool = true) throws {
            try meter.work(subsystem: .compileWorkUnits)
            try meter.require(key ? .keyBytes : .stringBytes, UInt64(bytes.count) + 1)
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

        mutating func unicodeEscape(into bytes: inout [UInt8], key: Bool) throws {
            var value = try hex4()
            if (0xD800...0xDBFF).contains(value) {
                try expect(92); try expect(117)
                let low = try hex4()
                guard (0xDC00...0xDFFF).contains(low) else { throw failure() }
                value = 0x10000 + (value - 0xD800) * 1024 + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(value) else { throw failure() }
            for byte in String(scalar).utf8 { try append(byte, to: &bytes, key: key) }
        }

        mutating func quoted() throws -> JSONKey {
            let bytes = try quotedBytes(key: true)
            return try key(bytes)
        }

        mutating func quotedBytes(key: Bool) throws -> [UInt8] {
            let quote = try next()
            var bytes: [UInt8] = []
            while let byte = peek {
                _ = try next()
                if byte == quote { return bytes }
                guard byte >= 32 else { throw failure() }
                if byte != 92 { try append(byte, to: &bytes, key: key); continue }
                let escape = try next()
                switch escape {
                case quote, 92, 47: try append(escape, to: &bytes, key: key)
                case 98: try append(8, to: &bytes, key: key)
                case 102: try append(12, to: &bytes, key: key)
                case 110: try append(10, to: &bytes, key: key)
                case 114: try append(13, to: &bytes, key: key)
                case 116: try append(9, to: &bytes, key: key)
                case 117: try unicodeEscape(into: &bytes, key: key)
                default: throw failure()
                }
            }
            throw failure()
        }

        mutating func enter() throws {
            // Temporary development ceiling on combined recursive grammar
            // scopes, including the outermost filter. Caller limits may be lower.
            guard nesting < 32 else { throw failure(.nestingLimit) }
            try meter.require(.evaluationFrames, UInt64(nesting + 1))
            nesting += 1
            try meter.retain(JSONLogicalWeights.frame)
        }

        mutating func leave() throws {
            nesting -= 1
            try meter.release(JSONLogicalWeights.frame)
        }

        mutating func token(_ spelling: String) throws -> Bool {
            // Lookahead is bounded by these fixed grammar tokens.
            let bytes = spelling.utf8
            for (i, byte) in bytes.enumerated() {
                try meter.work(subsystem: .compileWorkUnits)
                guard i < source.count - offset, source[offset + i] == byte else { return false }
            }
            for _ in bytes { _ = try next() }
            return true
        }

        mutating func logicalOr() throws -> JSONPathPredicate {
            try meter.retain(JSONLogicalWeights.frame)
            var terms = [try logicalAnd()]
            while try token("||") {
                try spaces(); try retainPlan(JSONLogicalWeights.frame)
                terms.append(try logicalAnd())
            }
            if terms.count == 1 { try meter.release(JSONLogicalWeights.frame); return terms[0] }
            try meter.charge(.compiledPlanBytes, JSONLogicalWeights.frame)
            try retainPlan(JSONLogicalWeights.node)
            return .any(terms)
        }

        mutating func logicalAnd() throws -> JSONPathPredicate {
            try meter.retain(JSONLogicalWeights.frame)
            var terms = [try basic()]
            while try token("&&") {
                try spaces(); try retainPlan(JSONLogicalWeights.frame)
                terms.append(try basic())
            }
            if terms.count == 1 { try meter.release(JSONLogicalWeights.frame); return terms[0] }
            try meter.charge(.compiledPlanBytes, JSONLogicalWeights.frame)
            try retainPlan(JSONLogicalWeights.node)
            return .all(terms)
        }

        mutating func basic() throws -> JSONPathPredicate {
            let negated = try take(33)
            if negated { try spaces() }
            let result: JSONPathPredicate
            if try take(40) {
                try enter(); try spaces()
                result = try logicalOr()
                try expect(41); try leave(); try spaces()
            } else {
                let left = try atom()
                try spaces()
                if let op = try comparison() {
                    guard !negated else { throw failure() }
                    try spaces()
                    let right = try atom()
                    try spaces(); try retainPlan(JSONLogicalWeights.node)
                    result = .compare(try asValue(left), op, try asValue(right))
                } else {
                    switch left {
                    case .query(let query):
                        try retainPlan(JSONLogicalWeights.node)
                        result = .exists(query)
                    case .logical(let expression): result = expression
                    case .value: throw failure()
                    }
                }
            }
            if negated { try retainPlan(JSONLogicalWeights.node); return .not(result) }
            return result
        }

        mutating func comparison() throws -> JSONPathComparison? {
            for (text, op) in [("==", JSONPathComparison.equal), ("!=", .notEqual),
                               ("<=", .lessEqual), (">=", .greaterEqual), ("<", .less), (">", .greater)] {
                if try token(text) { return op }
            }
            return nil
        }

        func asValue(_ atom: JSONPathAtom) throws -> JSONPathOperand {
            switch atom {
            case .value(let value): return value
            case .logical: throw failure()
            case .query(let query):
                guard query.singular else { throw failure() }
                return .query(query)
            }
        }

        mutating func query() throws -> JSONPathQuery {
            let root = try next() == 36
            try retainPlan(JSONLogicalWeights.node)
            var segments: [JSONPathSegment] = []
            var singular = true
            while true {
                try spaces()
                guard peek == 46 || peek == 91 else { break }
                let part = try segment()
                singular = singular && part.singular
                segments.append(part.segment)
            }
            return .init(root: root, segments: segments, singular: singular)
        }

        mutating func atom() throws -> JSONPathAtom {
            if peek == 36 || peek == 64 { return .query(try query()) }
            try retainPlan(JSONLogicalWeights.node)
            if peek == 34 || peek == 39 {
                let bytes = try quotedBytes(key: false)
                try retainPlan(UInt64(bytes.count))
                for _ in bytes { try meter.work(subsystem: .compileWorkUnits) }
                let value = String(decoding: bytes, as: UTF8.self)
                try meter.release(UInt64(bytes.count))
                return .value(.literal(.string(value)))
            }
            if let byte = peek, byte == 45 || Self.digit(byte) {
                let start = offset
                while let b = peek, Self.digit(b) || [45, 43, 46, 101, 69].contains(b) {
                    _ = try next()
                    try meter.require(.numberTokenBytes, UInt64(offset - start))
                }
                // Reserve an upper bound for the coefficient and original
                // lexeme before handing the token to the shared number parser.
                let size = UInt64(offset - start)
                try meter.charge(.compiledPlanBytes, size)
                try meter.charge(.compiledPlanBytes, size)
                do {
                    let number = try JSONNumber.parse(source[start..<offset], meter: &meter)
                    return .value(.literal(.number(number)))
                } catch let error as JSONFailure where error.category == .syntax {
                    // Report the query-relative start of the rejected literal.
                    throw JSONPathSyntaxFailure(reason: .invalidSyntax, byteOffset: UInt64(start))
                }
            }
            if try token("true") { return .value(.literal(.boolean(true))) }
            if try token("false") { return .value(.literal(.boolean(false))) }
            if try token("null") { return .value(.literal(.null)) }
            if try token("length(") {
                try enter(); try spaces()
                let arg = try asValue(atom())
                try spaces(); try expect(41); try leave()
                return .value(.length(arg))
            }
            let count = try token("count(")
            if try count || token("value(") {
                try enter(); try spaces()
                guard peek == 36 || peek == 64 else { throw failure() }
                let arg = try query()
                try expect(41); try leave()
                return .value(count ? .count(arg) : .singleValue(arg))
            }
            let entire = try token("match(")
            if try entire || token("search(") {
                try enter(); try spaces()
                let subject = try asValue(atom())
                try spaces(); try expect(44); try spaces()
                let pattern = try asValue(atom())
                try spaces(); try expect(41); try leave()
                return .logical(.regex(subject, pattern, entire: entire))
            }
            throw failure()
        }
    }
}
