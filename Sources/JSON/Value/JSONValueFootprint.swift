// SPDX-License-Identifier: Apache-2.0
/// Additive footprint of an admitted value: what owned admission charges as
/// nodes, aggregate text and retained logical bytes, plus the exact compact
/// output size. Every quantity is a sum of per-node contributions, so an edit
/// changes it only along the edited path; Patch updates it per operation
/// instead of re-walking the staged document.
package struct JSONValueFootprint: Equatable, Sendable {
    package var nodes: UInt64 = 0
    package var textBytes: UInt64 = 0
    package var ownedBytes: UInt64 = 0
    package var outputBytes: UInt64 = 0
    package init() {}

    /// The whole subtree; `nodes` is also the traversal length to charge as work.
    package static func of(_ value: JSON, options: JSONWritingOptions) -> Self {
        var result = Self(), stack: [JSON] = [value]
        while let value = stack.popLast() {
            result.addLocal(value, options: options)
            switch value {
            case .array(let values): stack.append(contentsOf: values)
            case .object(let object): for member in object { stack.append(member.value) }
            case .null, .boolean, .string, .number: break
            }
        }
        return result
    }
    /// One node's own contribution, excluding child subtrees. Member keys belong
    /// to their object, matching where admission charges them.
    package mutating func addLocal(_ value: JSON, options: JSONWritingOptions) {
        nodes &+= 1; ownedBytes &+= JSONLogicalWeights.node
        switch value {
        case .null: outputBytes &+= 4
        case .boolean(let boolean): outputBytes &+= boolean ? 4 : 5
        case .string(let text):
            let count = UInt64(text.utf8.count)
            textBytes &+= count; ownedBytes &+= count; outputBytes &+= JSONCompactSize.quoted(text)
        case .number(let number):
            ownedBytes &+= UInt64(number.components.digits.count)
            if let lexeme = number.originalLexeme { ownedBytes &+= UInt64(lexeme.utf8.count) }
            outputBytes &+= JSONCompactSize.number(number, options: options)
        case .array(let values):
            ownedBytes &+= JSONLogicalWeights.arraySlot &* UInt64(values.count)
            outputBytes &+= 2 &+ UInt64(Swift.max(values.count - 1, 0))
        case .object(let object):
            ownedBytes &+= object.exactIndex.retainedBytes
            outputBytes &+= 2 &+ UInt64(Swift.max(object.count - 1, 0))
            for member in object {
                let key = member.key.string, count = UInt64(key.utf8.count)
                textBytes &+= count; ownedBytes &+= count &+ JSONLogicalWeights.member
                outputBytes &+= JSONCompactSize.quoted(key) &+ 1
            }
        }
    }
    package static func &+ (lhs: Self, rhs: Self) -> Self {
        var result = lhs
        result.nodes &+= rhs.nodes; result.textBytes &+= rhs.textBytes
        result.ownedBytes &+= rhs.ownedBytes; result.outputBytes &+= rhs.outputBytes
        return result
    }
    package static func &- (lhs: Self, rhs: Self) -> Self {
        var result = lhs
        result.nodes &-= rhs.nodes; result.textBytes &-= rhs.textBytes
        result.ownedBytes &-= rhs.ownedBytes; result.outputBytes &-= rhs.outputBytes
        return result
    }
}
