// SPDX-License-Identifier: Apache-2.0
import JSON

package struct JSONSchemaVocabulary: OptionSet, Sendable {
    package let rawValue: UInt16
    package init(rawValue: UInt16) { self.rawValue = rawValue }
    package static let core = Self(rawValue: 1 << 0)
    package static let applicator = Self(rawValue: 1 << 1)
    package static let validation = Self(rawValue: 1 << 2)
    package static let unevaluated = Self(rawValue: 1 << 3)
    package static let metadata = Self(rawValue: 1 << 4)
    package static let formatAnnotation = Self(rawValue: 1 << 5)
    package static let formatAssertion = Self(rawValue: 1 << 6)
    package static let content = Self(rawValue: 1 << 7)
    /// The resource declares Draft 7 (only with ``JSONSchemaCompatibility/historicDialects``).
    package static let draft7 = Self(rawValue: 1 << 8)
    /// The resource declares Draft 2019-09 (only with ``JSONSchemaCompatibility/historicDialects``).
    package static let draft2019 = Self(rawValue: 1 << 9)
    /// `dependencies` asserts and applies: Draft 7, or ``JSONSchemaCompatibility/legacyDependencies``.
    package static let dependencies = Self(rawValue: 1 << 10)
    package static let standard: Self = [.core,.applicator,.validation,.unevaluated,.metadata,.formatAnnotation,.content]
    /// Whether the resource is processed under a draft before 2020-12.
    package var isHistoric: Bool { !isDisjoint(with: [.draft7, .draft2019]) }
    package func applies(_ keyword: JSONSchemaPlan.Keyword) -> Bool {
        if contains(.draft7) {
            switch keyword {
            case .anchor,.dynamicAnchor,.dynamicRef,.vocabulary,.defs,.prefixItems,.dependentSchemas,.dependentRequired,
                 .unevaluatedProperties,.unevaluatedItems,.minContains,.maxContains,.deprecated,.contentSchema: return false
            default: break
            }
        } else if contains(.draft2019) {
            switch keyword {
            case .dynamicAnchor,.dynamicRef,.prefixItems: return false
            default: break
            }
        }
        switch keyword {
        case .id,.schema,.ref,.dynamicRef,.anchor,.dynamicAnchor,.vocabulary,.defs,.comment,.definitions,.dependencies: return contains(.core)
        case .allOf,.anyOf,.oneOf,.not,.if,.then,.else,.prefixItems,.items,.contains,.properties,.patternProperties,.additionalProperties,.propertyNames,.dependentSchemas: return contains(.applicator)
        case .unevaluatedProperties,.unevaluatedItems: return contains(.unevaluated)
        case .type,.enum,.const,.multipleOf,.minimum,.maximum,.exclusiveMinimum,.exclusiveMaximum,.minLength,.maxLength,.pattern,.minItems,.maxItems,.uniqueItems,.minContains,.maxContains,.minProperties,.maxProperties,.required,.dependentRequired: return contains(.validation)
        case .title,.description,.default,.examples,.deprecated,.readOnly,.writeOnly: return contains(.metadata)
        case .format: return contains(.formatAnnotation) || contains(.formatAssertion)
        case .contentEncoding,.contentMediaType,.contentSchema: return contains(.content)
        }
    }
}
