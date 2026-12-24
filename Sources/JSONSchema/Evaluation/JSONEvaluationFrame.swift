// SPDX-License-Identifier: Apache-2.0
import JSON

/// Continuations are lazy: a container schedules one child, rather than retaining every pending child.
package struct JSONEvaluationFrame {
    package enum Step {
        case references(Int)
        case composition(JSONSchemaPlan.Keyword, Int, Int)
        case condition
        case properties(Int)
        case patterns(Int, Int)
        case additionalProperties(Int)
        case propertyNames(Int)
        case dependentSchemas(Int)
        case prefixItems(Int)
        case items(Int)
        case contains(Int, Int)
        case unevaluatedProperties(Int)
        case unevaluatedItems(Int)
        case finish
    }
    package enum Return {
        case reference
        case composition(JSONSchemaPlan.Keyword)
        case condition
        case property(JSONSchemaPlan.Keyword, JSONKey)
        case propertyName
        case dependency
        case item(JSONSchemaPlan.Keyword, Int)
        case contains(Int)
    }
    package struct Outcome {
        var valid = true
        var evaluated = JSONAnnotationState()
        var issues: [JSONValidationIssue] = []
        var annotations: [JSONEvaluationAnnotation] = []
        var diagnosticsComplete = true
        var ownedIssueBytes: UInt64 = 0
        var ownedAnnotationOutputBytes: UInt64 = 0
        var ownedAnnotationBytes: UInt64 = 0
    }
    /// The members that `properties` and `patternProperties` applied to, by position.
    package struct Members {
        private var first: UInt64 = 0
        private var rest: [UInt64] = []
        func contains(_ index: Int) -> Bool {
            if index < 64 { return first & (1 << UInt64(index)) != 0 }
            let word = index / 64 - 1
            return word < rest.count && rest[word] & (1 << UInt64(index % 64)) != 0
        }
        /// Returns the bytes this insertion retained; the frame owns them.
        mutating func insert(_ index: Int, meter: inout JSONWorkMeter) throws -> UInt64 {
            if index < 64 { first |= 1 << UInt64(index); return 0 }
            let word = index / 64 - 1
            var owned: UInt64 = 0
            while rest.count <= word { try meter.work(); try meter.retain(8); owned += 8; rest.append(0) }
            rest[word] |= 1 << UInt64(index % 64)
            return owned
        }
    }
    package struct ApplicatorAnnotation { let keyword: JSONSchemaPlan.Keyword; var locations = JSONAnnotationState() }
    package var applicatorAnnotations: [ApplicatorAnnotation] = []
    package let node: Int
    package let instance: JSON
    package let path: [JSONLocationComponent]
    package let trace: [JSONKey]
    package let scope: [Int]
    package var steps: [Step] = []
    package var returning: Return?
    // Nil for every legacy invocation, including meta-schema validation.
    package var detail: JSONDetailedArena? = nil
    package var detailIndex = 0
    package var detailApplication: JSONSchemaPlan.Keyword? = nil
    package var outcome = Outcome()
    package var branch = Outcome()
    package var staticProperties = Members()
    package var containsMatches = JSONAnnotationState()
    package var pending: Return?
    package var ownedBytes: UInt64 = 0
}
