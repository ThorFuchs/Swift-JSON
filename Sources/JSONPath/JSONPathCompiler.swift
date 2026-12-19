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
        try JSONFailure.checkCancellation()
        try limits.validate()
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        let plan = try compileAccounted(query, meter: &meter)
        return .init(result: plan, statistics: meter.statistics())
    }

    // CLI-owned invocation: use the same noncopyable ledger on every exit.
    package static func compileAccounted(_ query: String, meter: inout JSONWorkMeter) throws -> JSONPathPlan {
        try meter.checkpoint()
        var source: [UInt8] = []
        for byte in query.utf8 {
            try meter.work(subsystem: .compileWorkUnits)
            try meter.require(.inputBytes, UInt64(source.count) + 1)
            try meter.retain(1)
            source.append(byte)
        }
        var parser = Parser(source: source, meter: consume meter)
        let plan: JSONPathPlan
        do { plan = try parser.compile() }
        catch { parser.meter.recordFailure(error); meter = parser.takeMeter(); throw error }
        meter = parser.takeMeter()
        return plan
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

        consuming func takeMeter() -> JSONWorkMeter { consume meter }

        mutating func compile() throws -> JSONPathPlan {
            try expect(36) // $
            var segments: [JSONPathSegment] = []
            try retainPlan(JSONLogicalWeights.frame)
            while peek != nil {
                try spaces()
                segments.append(try parseSegment())
            }
            try meter.checkpoint()
            try meter.release(UInt64(source.count))
            return .init(segments: segments)
        }

        // Suspended grammar calls are ordinary invocation-owned continuations,
        // not native/WASM call frames. Their arrays transfer ownership when a
        // continuation is consumed; flat selector/term lists stay amortized.
        private enum Step {
            case segment, segmentBracket(descendant: Bool)
            case bracket, bracketNext(first: Int, selectors: [JSONPathSelector])
            case selector, filterEnd
            case orStart, orNext([JSONPathPredicate])
            case andStart, andNext([JSONPathPredicate])
            case basic, groupEnd(negated: Bool), basicLeft(negated: Bool)
            case basicRight(JSONPathAtom, JSONPathComparison)
            case query, queryNext(root: Bool, segments: [JSONPathSegment], singular: Bool)
            case querySegment(root: Bool, segments: [JSONPathSegment], singular: Bool)
            case atom, queryAtom, lengthEnd, queryFunctionEnd(count: Bool)
            case regexSubject(entire: Bool), regexEnd(JSONPathOperand, entire: Bool)
        }

        private enum Parsed {
            case none
            case segment(JSONPathSegment, singular: Bool)
            case bracket([JSONPathSelector], singular: Bool)
            case selector(JSONPathSelector)
            case predicate(JSONPathPredicate)
            case query(JSONPathQuery)
            case atom(JSONPathAtom)
        }

        // A fixed portable logical reservation per continuation, separate
        // from the existing plan/grammar frame charges. It is not a native
        // stack or allocator-byte measurement. Charge before publication;
        // retire only after the step (including any child pushes) completes.
        private static var continuationWeight: UInt64 { 128 }

        private mutating func push(_ step: consuming Step, onto stack: inout [Step]) throws {
            try meter.retain(Self.continuationWeight)
            stack.append(consume step)
        }

        private mutating func parseSegment() throws -> JSONPathSegment {
            var stack: [Step] = []
            var result: Parsed = .none
            try push(.segment, onto: &stack)
            while let step = stack.popLast() {
                try meter.work(subsystem: .compileWorkUnits)
                let returned = consume result
                result = .none
                try advance(consume step, returned: consume returned, result: &result, stack: &stack)
                try meter.release(Self.continuationWeight)
            }
            guard case .segment(let segment, _) = result else { throw JSONFailure(.configuration, code: .invalidOperation) }
            return segment
        }

        // One nonrecursive grammar transition. The legacy lexical helpers,
        // charge ordering for grammar/plan payloads and 32-scope policy are
        // retained; each new transition also charges bounded compile work.
        private mutating func advance(_ step: consuming Step, returned: consuming Parsed,
                                      result: inout Parsed, stack: inout [Step]) throws {
            switch consume step {
            case .segment:
                if try take(46) {
                    let descendant = try take(46)
                    if descendant, peek == 91 {
                        try push(.segmentBracket(descendant: true), onto: &stack)
                        try push(.bracket, onto: &stack)
                    } else {
                        let selector: JSONPathSelector
                        let singular: Bool
                        if try take(42) { selector = .wildcard; singular = false }
                        else { selector = .name(try shorthand()); singular = !descendant }
                        try retainPlan(JSONLogicalWeights.node)
                        try retainPlan(JSONLogicalWeights.frame)
                        result = .segment(.init(descendant: descendant, selectors: [selector]), singular: singular)
                    }
                } else if peek == 91 {
                    try push(.segmentBracket(descendant: false), onto: &stack)
                    try push(.bracket, onto: &stack)
                } else { throw failure() }
            case .segmentBracket(let descendant):
                guard case .bracket(let selectors, let singular) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try retainPlan(JSONLogicalWeights.frame)
                result = .segment(.init(descendant: descendant, selectors: selectors), singular: !descendant && singular)
            case .bracket:
                try expect(91)
                let first = offset
                try spaces()
                try push(.bracketNext(first: first, selectors: []), onto: &stack)
                try push(.selector, onto: &stack)
            case .bracketNext(let first, var selectors):
                guard case .selector(let selection) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try retainPlan(JSONLogicalWeights.node)
                selectors.append(selection)
                try spaces()
                let close = offset
                if try take(93) {
                    var singular = false
                    if selectors.count == 1 {
                        switch selection {
                        case .name, .index:
                            try meter.work(2, subsystem: .compileWorkUnits)
                            singular = !Self.isSpace(source[first]) && !Self.isSpace(source[close - 1])
                        default: break
                        }
                    }
                    result = .bracket(selectors, singular: singular)
                } else {
                    try expect(44); try spaces()
                    try push(.bracketNext(first: first, selectors: consume selectors), onto: &stack)
                    try push(.selector, onto: &stack)
                }
            case .selector:
                if peek == 63 {
                    try enter(); _ = try next(); try spaces()
                    try push(.filterEnd, onto: &stack)
                    try push(.orStart, onto: &stack)
                } else { result = .selector(try leafSelector()) }
            case .filterEnd:
                guard case .predicate(let expression) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try leave()
                result = .selector(.filter(expression))
            case .orStart:
                try meter.retain(JSONLogicalWeights.frame)
                try push(.orNext([]), onto: &stack)
                try push(.andStart, onto: &stack)
            case .orNext(var terms):
                guard case .predicate(let term) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                terms.append(term)
                if try token("||") {
                    try spaces(); try retainPlan(JSONLogicalWeights.frame)
                    try push(.orNext(consume terms), onto: &stack)
                    try push(.andStart, onto: &stack)
                } else if terms.count == 1 {
                    try meter.release(JSONLogicalWeights.frame)
                    result = .predicate(terms[0])
                } else {
                    try meter.charge(.compiledPlanBytes, JSONLogicalWeights.frame)
                    try retainPlan(JSONLogicalWeights.node)
                    result = .predicate(.any(terms))
                }
            case .andStart:
                try meter.retain(JSONLogicalWeights.frame)
                try push(.andNext([]), onto: &stack)
                try push(.basic, onto: &stack)
            case .andNext(var terms):
                guard case .predicate(let term) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                terms.append(term)
                if try token("&&") {
                    try spaces(); try retainPlan(JSONLogicalWeights.frame)
                    try push(.andNext(consume terms), onto: &stack)
                    try push(.basic, onto: &stack)
                } else if terms.count == 1 {
                    try meter.release(JSONLogicalWeights.frame)
                    result = .predicate(terms[0])
                } else {
                    try meter.charge(.compiledPlanBytes, JSONLogicalWeights.frame)
                    try retainPlan(JSONLogicalWeights.node)
                    result = .predicate(.all(terms))
                }
            case .basic:
                let negated = try take(33)
                if negated { try spaces() }
                if try take(40) {
                    try enter(); try spaces()
                    try push(.groupEnd(negated: negated), onto: &stack)
                    try push(.orStart, onto: &stack)
                } else {
                    try push(.basicLeft(negated: negated), onto: &stack)
                    try push(.atom, onto: &stack)
                }
            case .groupEnd(let negated):
                guard case .predicate(let expression) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try expect(41); try leave(); try spaces()
                result = .predicate(try negate(expression, if: negated))
            case .basicLeft(let negated):
                guard case .atom(let left) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try spaces()
                if let op = try comparison() {
                    guard !negated else { throw failure() }
                    try spaces()
                    try push(.basicRight(left, op), onto: &stack)
                    try push(.atom, onto: &stack)
                } else {
                    let expression: JSONPathPredicate
                    switch left {
                    case .query(let query):
                        try retainPlan(JSONLogicalWeights.node)
                        expression = .exists(query)
                    case .logical(let predicate): expression = predicate
                    case .value: throw failure()
                    }
                    result = .predicate(try negate(expression, if: negated))
                }
            case .basicRight(let left, let op):
                guard case .atom(let right) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try spaces(); try retainPlan(JSONLogicalWeights.node)
                result = .predicate(.compare(try asValue(left), op, try asValue(right)))
            case .query:
                let root = try next() == 36
                try retainPlan(JSONLogicalWeights.node)
                try push(.queryNext(root: root, segments: [], singular: true), onto: &stack)
            case .queryNext(let root, let segments, let singular):
                try spaces()
                if peek == 46 || peek == 91 {
                    try push(.querySegment(root: root, segments: segments, singular: singular), onto: &stack)
                    try push(.segment, onto: &stack)
                } else { result = .query(.init(root: root, segments: segments, singular: singular)) }
            case .querySegment(let root, var segments, let singular):
                guard case .segment(let segment, let partSingular) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                segments.append(segment)
                try push(.queryNext(root: root, segments: consume segments, singular: singular && partSingular), onto: &stack)
            case .atom:
                if peek == 36 || peek == 64 {
                    try push(.queryAtom, onto: &stack)
                    try push(.query, onto: &stack)
                } else {
                    try retainPlan(JSONLogicalWeights.node)
                    if let literal = try literalAtom() { result = .atom(literal) }
                    else if try token("length(") {
                        try enter(); try spaces()
                        try push(.lengthEnd, onto: &stack)
                        try push(.atom, onto: &stack)
                    } else {
                        let count = try token("count(")
                        if try count || token("value(") {
                            try enter(); try spaces()
                            guard peek == 36 || peek == 64 else { throw failure() }
                            try push(.queryFunctionEnd(count: count), onto: &stack)
                            try push(.query, onto: &stack)
                        } else {
                            let entire = try token("match(")
                            guard try entire || token("search(") else { throw failure() }
                            try enter(); try spaces()
                            try push(.regexSubject(entire: entire), onto: &stack)
                            try push(.atom, onto: &stack)
                        }
                    }
                }
            case .queryAtom:
                guard case .query(let query) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                result = .atom(.query(query))
            case .lengthEnd:
                guard case .atom(let atom) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                let argument = try asValue(atom)
                try spaces(); try expect(41); try leave()
                result = .atom(.value(.length(argument)))
            case .queryFunctionEnd(let count):
                guard case .query(let query) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                try expect(41); try leave()
                result = .atom(.value(count ? .count(query) : .singleValue(query)))
            case .regexSubject(let entire):
                guard case .atom(let atom) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                let subject = try asValue(atom)
                try spaces(); try expect(44); try spaces()
                try push(.regexEnd(subject, entire: entire), onto: &stack)
                try push(.atom, onto: &stack)
            case .regexEnd(let subject, let entire):
                guard case .atom(let atom) = consume returned else { throw JSONFailure(.configuration, code: .invalidOperation) }
                let pattern = try asValue(atom)
                try spaces(); try expect(41); try leave()
                result = .atom(.logical(.regex(subject, pattern, entire: entire)))
            }
        }

        private mutating func negate(_ expression: JSONPathPredicate, if negated: Bool) throws -> JSONPathPredicate {
            if negated { try retainPlan(JSONLogicalWeights.node); return .not(expression) }
            return expression
        }

        static func isSpace(_ byte: UInt8) -> Bool {
            byte == 32 || byte == 9 || byte == 10 || byte == 13
        }

        mutating func leafSelector() throws -> JSONPathSelector {
            switch peek {
            case 34, 39: return .name(try quoted())
            case 42: _ = try next(); return .wildcard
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
            try meter.work(UInt64(bytes.count), subsystem: .compileWorkUnits)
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
            // Combined ceiling on suspended grammar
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

        mutating func literalAtom() throws -> JSONPathAtom? {
            if peek == 34 || peek == 39 {
                let bytes = try quotedBytes(key: false)
                try retainPlan(UInt64(bytes.count))
                try meter.work(UInt64(bytes.count), subsystem: .compileWorkUnits)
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
            return nil
        }
    }
}
