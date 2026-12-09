// SPDX-License-Identifier: Apache-2.0
import JSON

package struct JSONPathQuery: Sendable, Equatable {
    package let root: Bool
    package let segments: [JSONPathSegment]
    package let singular: Bool
}

package enum JSONPathComparison: Sendable, Equatable {
    case equal, notEqual, less, lessEqual, greater, greaterEqual
}

package indirect enum JSONPathOperand: Sendable, Equatable {
    case literal(JSON)
    case query(JSONPathQuery)
    case length(JSONPathOperand)
    case count(JSONPathQuery)
    case singleValue(JSONPathQuery)
}

// Queries may be tested for presence or coerced to values only if singular.
enum JSONPathAtom {
    case query(JSONPathQuery)
    case value(JSONPathOperand)
}

package indirect enum JSONPathPredicate: Sendable, Equatable {
    case exists(JSONPathQuery)
    case compare(JSONPathOperand, JSONPathComparison, JSONPathOperand)
    case not(JSONPathPredicate)
    case all([JSONPathPredicate])
    case any([JSONPathPredicate])
}
