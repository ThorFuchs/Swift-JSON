// SPDX-License-Identifier: Apache-2.0
// Original bounded matching of array records by an identifying member.

/// How two arrays of records correspond when elements are matched by a key.
///
/// Applying the parts in order turns the source array into the target array:
/// edit the pairs in place, remove `removed` from the highest index down, run
/// `moves`, then insert `added` in ascending order.
package struct JSONArrayMatchPlan: Sendable {
    package struct Pair: Sendable { package let source: Int, target: Int }
    package struct Move: Sendable { package let from: Int, to: Int }
    /// Elements with the same identifier, in source order.
    package private(set) var pairs: [Pair] = []
    /// Source positions without a counterpart, ascending.
    package private(set) var removed: [Int] = []
    /// Target positions without a counterpart, ascending.
    package private(set) var added: [Int] = []
    /// The fewest moves that bring the surviving elements into target order. Each
    /// `from` is a position when the move starts, each `to` one after its removal.
    package private(set) var moves: [Move] = []
    /// Logical bytes the caller releases when it drops the plan.
    package private(set) var retainedBytes: UInt64 = 0

    /// Identifiers are strings (exact scalars) or numbers (decimal value).
    private enum Identifier: Hashable { case string(JSONKey), number(JSONNumber) }

    /// Matches two arrays, or returns nil unless every element on both sides is an
    /// object whose `key` member is a string or number that is unique on its side.
    package static func make(from source: [JSON], to target: [JSON], key: JSONKey, meter: inout JSONWorkMeter) throws -> Self? {
        let entries = UInt64(source.count) + UInt64(target.count)
        let scratch = entries * (JSONLogicalWeights.indexSlot + JSONLogicalWeights.frame)
        try meter.retain(scratch)
        defer { try? meter.release(scratch) }
        guard let sources = try identifiers(source, key: key, meter: &meter),
              let targets = try identifiers(target, key: key, meter: &meter) else { return nil }

        var plan = Self()
        // `ranks[slot]` is the target order of each surviving source element.
        var sourceOf = [Int?](repeating: nil, count: target.count)
        for (position, identifier) in sources.order.enumerated() {
            try meter.work()
            if let counterpart = targets.positions[identifier] {
                plan.pairs.append(.init(source: position, target: counterpart))
                sourceOf[counterpart] = plan.pairs.count - 1
            } else { plan.removed.append(position) }
        }
        var slots: [Int] = [], ranks = [Int](repeating: 0, count: plan.pairs.count)
        for (position, slot) in sourceOf.enumerated() {
            try meter.work()
            if let slot { ranks[slot] = slots.count; slots.append(slot) } else { plan.added.append(position) }
        }
        plan.moves = try moves(ranks: ranks, slots: slots, meter: &meter)
        plan.retainedBytes = JSONLogicalWeights.frame
            * UInt64(plan.pairs.count + plan.removed.count + plan.added.count + plan.moves.count)
        try meter.retain(plan.retainedBytes)
        return plan
    }

    private static func identifiers(_ elements: [JSON], key: JSONKey, meter: inout JSONWorkMeter) throws -> (order: [Identifier], positions: [Identifier: Int])? {
        var order: [Identifier] = [], positions: [Identifier: Int] = [:]
        for (position, element) in elements.enumerated() {
            try meter.work()
            guard case .object(let object) = element else { return nil }
            let identifier: Identifier
            switch try object.lookup(key.string, meter: &meter) {
            case .string(let text): identifier = .string(try JSONKey(text, meter: &meter))
            case .number(let number):
                try meter.work(UInt64(number.coefficientDigitCount), subsystem: .numericWorkUnits)
                identifier = .number(number)
            default: return nil
            }
            guard positions.updateValue(position, forKey: identifier) == nil else { return nil }
            order.append(identifier)
        }
        return (order, positions)
    }

    /// Keeps a longest increasing run of `ranks` in place and moves every other element
    /// directly behind its predecessor in target order.
    private static func moves(ranks: [Int], slots: [Int], meter: inout JSONWorkMeter) throws -> [Move] {
        let count = ranks.count
        // Longest increasing subsequence: `tails[n]` ends the best run of length n + 1.
        var tails: [Int] = [], previous = [Int](repeating: -1, count: count)
        for slot in 0..<count {
            var low = 0, high = tails.count
            while low < high {
                try meter.work()
                let middle = (low + high) / 2
                if ranks[tails[middle]] < ranks[slot] { low = middle + 1 } else { high = middle }
            }
            try meter.work()
            if low > 0 { previous[slot] = tails[low - 1] }
            if low == tails.count { tails.append(slot) } else { tails[low] = slot }
        }
        if tails.count == count { return [] }
        var kept = [Bool](repeating: false, count: count)
        var cursor = tails.last ?? -1
        while cursor >= 0 { try meter.work(); kept[cursor] = true; cursor = previous[cursor] }

        // For each slot: kept elements in front of it, and the rank of the next kept one.
        var keptBefore = [Int](repeating: 0, count: count), nextKept = [Int](repeating: count, count: count)
        var running = 0, next = count
        for slot in 0..<count { try meter.work(); keptBefore[slot] = running; if kept[slot] { running += 1 } }
        for slot in (0..<count).reversed() { try meter.work(); nextKept[slot] = next; if kept[slot] { next = ranks[slot] } }

        // Elements still waiting for their move, countable by slot prefix.
        var waiting = PrefixCounter(count: count)
        for slot in 0..<count where !kept[slot] { try waiting.add(1, at: slot, meter: &meter) }
        var moves: [Move] = []
        var anchor = -1, keptPlaced = 0
        for rank in 0..<count {
            try meter.work()
            let slot = slots[rank]
            if kept[slot] { anchor = slot; keptPlaced += 1; continue }
            // In front of `slot`: waiting elements, placed elements that belong before the
            // next kept element, and kept elements whose turn is still to come.
            let from = try waiting.count(before: slot, meter: &meter) + min(rank, nextKept[slot])
                + max(0, keptBefore[slot] - keptPlaced)
            try waiting.add(-1, at: slot, meter: &meter)
            // Behind the `rank` placed elements and what still waits in front of the last kept one.
            let to = rank + (anchor < 0 ? 0 : try waiting.count(before: anchor, meter: &meter))
            moves.append(.init(from: from, to: to))
        }
        return moves
    }

    /// A Fenwick tree: updates and prefix counts in logarithmic time.
    private struct PrefixCounter {
        private var sums: [Int]
        init(count: Int) { sums = [Int](repeating: 0, count: count + 1) }
        mutating func add(_ amount: Int, at position: Int, meter: inout JSONWorkMeter) throws {
            var index = position + 1
            while index < sums.count { try meter.work(); sums[index] += amount; index += index & -index }
        }
        func count(before position: Int, meter: inout JSONWorkMeter) throws -> Int {
            var index = position, total = 0
            while index > 0 { try meter.work(); total += sums[index]; index -= index & -index }
            return total
        }
    }
}
