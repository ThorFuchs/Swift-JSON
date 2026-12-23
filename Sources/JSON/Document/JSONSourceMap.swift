// SPDX-License-Identifier: Apache-2.0
/// A half-open range of zero-based byte offsets in owned source bytes.
public struct JSONSourceSpan: Sendable, Equatable {
    /// The included zero-based starting byte offset.
    public let start: UInt64
    /// The excluded zero-based ending byte offset.
    public let end: UInt64
    package init(start: UInt64, end: UInt64) { self.start = start; self.end = end }
}
/// Bounded source spans for values and member keys, addressed by typed paths.
public struct JSONSourceMap: Sendable {
    /// A source range associated with one value or decoded member key.
    public struct Entry: Sendable {
        /// The source token associated with a mapping entry.
        public enum Kind: Sendable {
            /// The byte span of a complete JSON value.
            case value
            /// The byte span of the original encoded object-key token.
            case memberKey
        }
        /// The typed value path for this entry.
        public let path: [JSONLocationComponent]
        /// Whether this entry describes a value or a member-key token.
        public let kind: Kind
        /// The half-open source byte range for this entry.
        public let span: JSONSourceSpan
    }
    /// Owned mapping entries in parser traversal order.
    public let entries: [Entry]
    package init(entries: [Entry]) { self.entries = entries }
    /// Looks up a bounded source span by typed path and entry kind.
    ///
    /// - Returns: The matching half-open byte range, or nil.
    /// - Throws: Resource or configuration failure, or cancellation.
    ///
    /// - Parameters:
    ///   - path: The typed source path.
    ///   - kind: Whether to select a value or member-key token.
    ///   - limits: Finite inclusive capacities and work quotas for this call.
    public func span(at path: [JSONLocationComponent], kind: Entry.Kind = .value, limits: JSONLimits = .balanced) throws -> JSONSourceSpan? {
        var meter = try JSONWorkMeter(limits: limits, domain: .core)
        return try span(at: path, kind: kind, meter: &meter)
    }
    package func span(at path: [JSONLocationComponent], kind: Entry.Kind = .value, meter: inout JSONWorkMeter) throws -> JSONSourceSpan? {
        for entry in entries {
            try meter.work()
            if entry.kind != kind || entry.path.count != path.count { continue }
            var equal = true
            for (a, b) in zip(entry.path, path) {
                try meter.work()
                switch (a, b) {
                case (.index(let l), .index(let r)): equal = l == r
                case (.key(let l), .key(let r)): equal = try JSONComparison.textEquals(l.string, r.string, meter: &meter)
                default: equal = false
                }
                if !equal { break }
            }
            if equal { return entry.span }
        }
        return nil
    }
}

/// Collects the entries of a source map while `JSONMappedValueSink` receives tokens.
/// The parser has checked the grammar, so every call fits the open containers.
package struct JSONSourceMapBuilder {
    private struct Frame {
        let path: [JSONLocationComponent]
        let start: Int
        var nextIndex = 0
        /// The path of the member whose value comes next: its key entry and its value entry share one array.
        var member: [JSONLocationComponent]?
    }
    private var stack: [Frame] = []
    private var entries: [JSONSourceMap.Entry] = []
    package init() {}

    /// Each path is charged for its own components, whether or not it shares storage: one work unit per copied component.
    private func charge(_ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws {
        guard !path.isEmpty else { return }
        try meter.work(UInt64(path.count - 1)); try meter.retain(16 * UInt64(path.count))
    }
    private static func path(_ parent: [JSONLocationComponent], _ component: JSONLocationComponent) -> [JSONLocationComponent] {
        var path: [JSONLocationComponent] = []
        path.reserveCapacity(parent.count + 1); path.append(contentsOf: parent); path.append(component)
        return path
    }
    /// The path of the value that starts here.
    private mutating func valuePath(meter: inout JSONWorkMeter) throws -> [JSONLocationComponent] {
        guard !stack.isEmpty else { return [] }
        let last = stack.count - 1, path: [JSONLocationComponent]
        if let member = stack[last].member { path = member; stack[last].member = nil }
        else { path = Self.path(stack[last].path, .index(stack[last].nextIndex)); stack[last].nextIndex += 1 }
        try charge(path, meter: &meter)
        return path
    }
    private mutating func add(_ path: [JSONLocationComponent], _ kind: JSONSourceMap.Entry.Kind, _ start: Int, _ end: Int, meter: inout JSONWorkMeter) throws {
        try meter.charge(.sourceMapEntries); try meter.retain(JSONLogicalWeights.sourceMapEntry)
        entries.append(.init(path: path, kind: kind, span: .init(start: UInt64(start), end: UInt64(end))))
    }
    package mutating func key(_ key: JSONKey, at range: Range<Int>, meter: inout JSONWorkMeter) throws {
        let last = stack.count - 1, path = Self.path(stack[last].path, .key(key))
        try charge(path, meter: &meter)
        stack[last].member = path
        try add(path, .memberKey, range.lowerBound, range.upperBound, meter: &meter)
    }
    package mutating func open(at range: Range<Int>, meter: inout JSONWorkMeter) throws {
        let path = try valuePath(meter: &meter)
        try meter.retain(JSONLogicalWeights.frame)
        stack.append(Frame(path: path, start: range.lowerBound))
    }
    package mutating func close(at range: Range<Int>, meter: inout JSONWorkMeter) throws {
        let frame = stack.removeLast()
        try meter.release(JSONLogicalWeights.frame)
        try add(frame.path, .value, frame.start, range.upperBound, meter: &meter)
    }
    package mutating func scalar(at range: Range<Int>, meter: inout JSONWorkMeter) throws {
        try add(try valuePath(meter: &meter), .value, range.lowerBound, range.upperBound, meter: &meter)
    }
    package func finish() -> JSONSourceMap { .init(entries: entries) }
}
