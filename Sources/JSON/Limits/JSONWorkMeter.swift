// SPDX-License-Identifier: Apache-2.0
/// Fixed table of one counter per resource metric. Raw storage avoids the
/// copy-on-write uniqueness check an array pays on every store; the meter's hot
/// path does several per charged unit. Exactly one noncopyable meter or health
/// object owns each ledger and frees it once in its deinit. Callers index only
/// with `JSONResourceMetric.index` (an exhaustive literal switch, the same
/// indices `JSONLimits` uses for its bounds-checked maxima) or a latch slot 0, so
/// release builds skip the bounds check (8-10 % of codec instructions); debug
/// builds and every test run still check it.
@safe private struct JSONLedger {
    /// `JSONResourceMetric.allCases.count`, which would build its array on every use.
    private static let metricCount = JSONResourceMetric.allCases.count
    private let base: UnsafeMutablePointer<UInt64>
    private let count: Int
    init(count: Int = JSONLedger.metricCount) {
        unsafe base = .allocate(capacity: count)
        unsafe base.initialize(repeating: 0, count: count)
        self.count = count
    }
    subscript(index: Int) -> UInt64 {
        @inline(__always) get {
            assert(UInt(bitPattern: index) < UInt(bitPattern: count))
            return unsafe base[index]
        }
        @inline(__always) nonmutating set {
            assert(UInt(bitPattern: index) < UInt(bitPattern: count))
            unsafe base[index] = newValue
        }
    }
    func deallocate() { unsafe base.deallocate() }
}
private final class JSONMeterHealth {
    /// Terminal failure. Hot paths read the mirrored latch, which needs no
    /// dynamic exclusivity check; only failure paths touch this property.
    var failure: (any Error)? { didSet { latch[0] = failure == nil ? 0 : 1 } }
    private let latch = JSONLedger(count: 1)
    var hasFailed: Bool { @inline(__always) get { latch[0] != 0 } }
    /// Highest accepted capacity per metric; shared with continuations.
    let observed = JSONLedger()
    deinit { observed.deallocate(); latch.deallocate() }
}
package struct JSONWorkMeter: ~Copyable {
    /// Keeps the original health alive while a public inout callback borrows an
    /// accumulator. Replacing that accumulator cannot substitute a fresh ledger.
    package struct Continuation {
        private let health: JSONMeterHealth
        fileprivate init(health: JSONMeterHealth) { self.health = health }
        package func check(_ meter: inout JSONWorkMeter) throws {
            if let failure = health.failure { throw failure }
            guard health === meter.health else { throw JSONFailure(.configuration, code: .invalidOperation) }
            try meter.checkpoint()
        }
    }
    package var continuation: Continuation { Continuation(health: health) }
    package private(set) var limits: JSONLimits { didSet { refreshLimitCache() } }
    /// Fixed, invocation-owned ledgers. Raw storage avoids copy-on-write
    /// uniqueness checks on every charge; the meter is noncopyable and frees it.
    private let ceilings: JSONLedger
    private let health: JSONMeterHealth
    private let trackAcceptedCapacities: Bool
    /// False only for the unmetered conveniences, which have no way to report a cancellation.
    private let observesCancellation: Bool
    package private(set) var domain: JSONOperationDomain { didSet { facts = DomainFacts(domain) } }
    /// The domain, classified once: it is an open string-backed value, and comparing
    /// strings on every charge cost more than the charge itself.
    private var facts: DomainFacts
    /// Whether the operation is a streaming one, which also counts scanned nodes.
    package var isStreaming: Bool { facts.streaming }
    private let counters: JSONLedger
    private let retired: JSONLedger
    private var peak: UInt64 = 0
    private var sinceCancellationCheck: UInt64 = 0
    private var compilingEvaluation = false
    /// Invocation-local qualification observer. Nil in ordinary operations; it
    /// lets native tests rendezvous at an actual owned checkpoint without clocks.
    /// Observer execution itself is trusted test code, outside owned work quotas.
    package var checkpointObserver: (@Sendable (UInt64) -> Void)?
    /// Switches a composed invocation's accounting domain without replacing its ledger.
    /// Work already consumed and terminal health remain unchanged.
    package mutating func operationDomain(_ domain: JSONOperationDomain) throws {
        try checkpoint()
        self.domain = domain
    }
    package mutating func schemaEvaluationPhase(_ active: Bool) { compilingEvaluation = active }
    package init(limits: JSONLimits, domain: JSONOperationDomain, trackAcceptedCapacities: Bool = false) throws {
        try JSONFailure.checkCancellation()
        try limits.validate()
        // Validate before allocating the fixed ledger. Delegate only after both
        // throwing checks, so failure never destroys a partially initialized meter.
        self.init(validatedLimits: limits, domain: domain, trackAcceptedCapacities: trackAcceptedCapacities)
    }
    /// The meter of a non-throwing convenience such as a literal or `intValue`: offline
    /// limits, and no cancellation checks. The caller cannot throw, so a cancelled task
    /// would otherwise turn a valid value into a trap or into nil.
    package init(convenience domain: JSONOperationDomain) {
        self.init(validatedLimits: .offline, domain: domain, trackAcceptedCapacities: false, observesCancellation: false)
    }
    private init(validatedLimits limits: JSONLimits, domain: JSONOperationDomain, trackAcceptedCapacities: Bool,
                 observesCancellation: Bool = true) {
        self.observesCancellation = observesCancellation
        health = JSONMeterHealth()
        self.limits = limits; self.domain = domain; facts = DomainFacts(domain)
        self.trackAcceptedCapacities = trackAcceptedCapacities || domain == .coding
        counters = JSONLedger(); retired = JSONLedger(); ceilings = JSONLedger()
        refreshLimitCache()
    }
    deinit {
        counters.deallocate(); retired.deallocate(); ceilings.deallocate()
    }
    private func refreshLimitCache() {
        var index = 0
        for maximum in limits.orderedMaxima { ceilings[index] = maximum; index += 1 }
    }
    /// Latch an owned subsystem failure before cleaning up its scratch.
    package func recordFailure(_ error: any Error) {
        if health.failure == nil { health.failure = error }
    }
    package mutating func checkpoint() throws {
        if let failure = health.failure { throw failure }
        do {
            checkpointObserver?(used(.workUnits))
            if observesCancellation { try JSONFailure.checkCancellation() }
        } catch { health.failure = error; throw error }
    }
    package func used(_ metric: JSONResourceMetric) -> UInt64 { counters[metric.index] }
    @inline(__always)
    package mutating func require(_ metric: JSONResourceMetric, _ attempted: UInt64) throws {
        if attempted <= ceilings[metric.index], !health.hasFailed {
            if trackAcceptedCapacities && metric.isAcceptedCapacity {
                let observed = health.observed
                if attempted > observed[metric.index] { observed[metric.index] = attempted }
            }
            return
        }
        try requireSlow(metric, attempted)
    }
    @inline(never)
    private mutating func requireSlow(_ metric: JSONResourceMetric, _ attempted: UInt64) throws {
        if let failure = health.failure { throw failure }
        guard attempted <= ceilings[metric.index] else {
            let failure = violation(metric, attempted); health.failure = failure; throw failure
        }
        // Fixed-policy operations never tighten after admission. Coding and read
        // scopes retain the capacity history needed by restrict. Cumulative work
        // already lives in counters; live ownership must use current, not peak.
        if trackAcceptedCapacities {
            switch metric {
            case .workUnits, .numericWorkUnits, .compileWorkUnits, .evaluationWorkUnits,
                 .patchWorkUnits, .totalWorkUnits, .regexCompileWorkUnits,
                 .regexSearchWorkUnits, .aggregateRegexWorkUnits, .retainedBytes,
                 .regexRetainedBytes, .annotationBytes, .compiledPlanBytes: break
            default: health.observed[metric.index] = max(health.observed[metric.index], attempted)
            }
        }
    }
    private mutating func violation(_ metric: JSONResourceMetric, _ attempted: UInt64?, overflow: Bool = false) -> JSONFailure {
        let failure = JSONFailure(.resource, code: overflow ? .counterOverflow : .limitExceeded,
                    resource: .init(domain: domain, metric: metric, limit: limits[metric],
                                    attemptedUsage: attempted, overflow: overflow))
        if health.failure == nil { health.failure = failure }
        return failure
    }
    package mutating func adding(_ metric: JSONResourceMetric, _ current: UInt64, _ amount: UInt64) throws -> UInt64 {
        let (next, overflow) = current.addingReportingOverflow(amount)
        guard !overflow else {
            let failure = violation(metric, nil, overflow: true); health.failure = failure; throw failure
        }
        try require(metric, next)
        return next
    }
    @inline(__always)
    package mutating func charge(_ metric: JSONResourceMetric, _ amount: UInt64 = 1) throws {
        let index = metric.index, current = counters[index], next = current &+ amount
        if !facts.schemaCompilation, metric != .retainedBytes,
           next >= current, next <= ceilings[index], retired[index] <= UInt64.max &- next, !health.hasFailed {
            if trackAcceptedCapacities && metric.isAcceptedCapacity {
                let observed = health.observed
                if next > observed[index] { observed[index] = next }
            }
            counters[index] = next; return
        }
        try chargeSlow(metric, amount)
    }
    @inline(never)
    private mutating func chargeSlow(_ metric: JSONResourceMetric, _ amount: UInt64) throws {
        let next = try adding(metric, used(metric), amount)
        let (_, reportOverflow) = retired[metric.index].addingReportingOverflow(next)
        guard !reportOverflow else { throw violation(metric, nil, overflow: true) }
        if metric == .nodes && facts.schemaCompilation {
            let schemaNext = try adding(.schemaNodes, used(.schemaNodes), amount)
            let (_, overflow) = retired[JSONResourceMetric.schemaNodes.index].addingReportingOverflow(schemaNext)
            guard !overflow else { throw violation(.schemaNodes, nil, overflow: true) }
            counters[JSONResourceMetric.schemaNodes.index] = schemaNext
        }
        counters[metric.index] = next
        if metric == .retainedBytes { peak = max(peak, next) }
    }
    /// Split owned execution into blocks no larger than cancellationQuantum.
    /// Subsystem work is inside both the core and the operation-domain work ceiling.
    @inline(__always)
    package mutating func work(_ amount: UInt64 = 1, subsystem: JSONResourceMetric? = nil) throws {
        // Fast path: core work plus the domain quota and an optional subsystem quota,
        // inside the current cancellation quantum. Limits and cancellation take the slow path.
        // Staged evaluation work only exists while compiling (see workSlow).
        if !health.hasFailed {
            let quantum = ceilings[JSONResourceMetric.cancellationQuantum.index]
            if amount < quantum, sinceCancellationCheck < quantum &- amount,
               let core = admissible(JSONResourceMetric.workUnits.index, amount) {
                let domainIndex = facts.workQuotaIndex
                let domainNext = domainIndex < 0 ? 0 : admissible(domainIndex, amount)
                let subsystemNext = subsystem.map { admissible($0.index, amount) } ?? 0
                let stagedIndex = compilingEvaluation && facts.schemaCompilation ? JSONResourceMetric.evaluationWorkUnits.index : -1
                let stagedNext = stagedIndex < 0 ? 0 : admissible(stagedIndex, amount)
                if let domainNext, let subsystemNext, let stagedNext {
                    counters[JSONResourceMetric.workUnits.index] = core
                    if domainIndex >= 0 { counters[domainIndex] = domainNext }
                    if let subsystem { counters[subsystem.index] = subsystemNext }
                    if stagedIndex >= 0 { counters[stagedIndex] = stagedNext }
                    sinceCancellationCheck &+= amount; return
                }
            }
        }
        try workSlow(amount, subsystem: subsystem)
    }
    /// The next ledger value if `amount` fits its ceiling and report sum, else nil.
    @inline(__always)
    private func admissible(_ index: Int, _ amount: UInt64) -> UInt64? {
        let current = counters[index], next = current &+ amount
        guard next >= current, next <= ceilings[index], retired[index] <= UInt64.max &- next else { return nil }
        return next
    }
    @inline(never)
    private mutating func workSlow(_ amount: UInt64, subsystem: JSONResourceMetric?) throws {
        let total = try adding(.workUnits, used(.workUnits), amount)
        let domainMetric = facts.workQuota
        let domainNext = try domainMetric.map { try adding($0, used($0), amount) }
        let subsystemNext = try subsystem.map { try adding($0, used($0), amount) }
        let stagedEvaluation = try compilingEvaluation && facts.schemaCompilation ? adding(.evaluationWorkUnits, used(.evaluationWorkUnits), amount) : nil
        // Report totals include retired record/search work. Admit their sums
        // before committing any counter, just as charge() does for capacities.
        try requireReportSum(.workUnits, total)
        if let metric = domainMetric, let next = domainNext { try requireReportSum(metric, next) }
        if let metric = subsystem, let next = subsystemNext { try requireReportSum(metric, next) }
        if let next = stagedEvaluation { try requireReportSum(.evaluationWorkUnits, next) }
        let quantum = ceilings[JSONResourceMetric.cancellationQuantum.index]
        if amount >= quantum || sinceCancellationCheck >= quantum - amount {
            try checkpoint(); sinceCancellationCheck = 0
        } else { sinceCancellationCheck += amount }
        counters[JSONResourceMetric.workUnits.index] = total
        if let metric = domainMetric, let next = domainNext { counters[metric.index] = next }
        if let metric = subsystem, let next = subsystemNext { counters[metric.index] = next }
        if let next = stagedEvaluation { counters[JSONResourceMetric.evaluationWorkUnits.index] = next }
    }
    private mutating func requireReportSum(_ metric: JSONResourceMetric, _ next: UInt64) throws {
        let (_, overflow) = retired[metric.index].addingReportingOverflow(next)
        guard !overflow else { throw violation(metric, nil, overflow: true) }
    }
    /// Admission only: cancellation is observed by work() once per quantum.
    @inline(__always)
    package mutating func retain(_ bytes: UInt64) throws {
        let index = JSONResourceMetric.retainedBytes.index, current = counters[index], next = current &+ bytes
        if next >= current, next <= ceilings[index], !health.hasFailed {
            if !facts.schemaCompilation { counters[index] = next; if next > peak { peak = next }; return }
            // Compiler-owned bytes also count against the plan ceiling (see retainSlow).
            let planIndex = JSONResourceMetric.compiledPlanBytes.index, plan = counters[planIndex], planNext = plan &+ bytes
            if !trackAcceptedCapacities, planNext >= plan, planNext <= ceilings[planIndex] {
                counters[planIndex] = planNext; counters[index] = next; if next > peak { peak = next }; return
            }
        }
        try retainSlow(bytes)
    }
    @inline(never)
    private mutating func retainSlow(_ bytes: UInt64) throws {
        if let failure = health.failure { throw failure }
        let retained = try adding(.retainedBytes,used(.retainedBytes),bytes)
        let plan = try facts.schemaCompilation ? adding(.compiledPlanBytes,used(.compiledPlanBytes),bytes) : nil
        // Admit both ceilings atomically before any compiler-owned allocation, including scratch.
        if let plan { counters[JSONResourceMetric.compiledPlanBytes.index] = plan }
        counters[JSONResourceMetric.retainedBytes.index] = retained; peak = max(peak,retained)
    }
    /// Tightening keeps the same ledger. Earlier accepted capacities and consumed
    /// work must fit the new ceiling; failures stay terminal even if caught.
    package mutating func restrict(to requested: JSONLimits) throws {
        try checkpoint()
        guard trackAcceptedCapacities else { throw JSONFailure(.configuration, code: .invalidOperation) }
        let restricted = try limits.intersection(requested)
        limits = restricted
        for metric in JSONResourceMetric.allCases where metric != .cancellationQuantum {
            let live = metric == .retainedBytes || metric == .regexRetainedBytes || metric == .annotationBytes || metric == .compiledPlanBytes
            try require(metric, live ? used(metric) : max(used(metric), health.observed[metric.index]))
        }
        sinceCancellationCheck = 0
    }
    /// Bootstrap configuration preserves all admission history and the same terminal ledger.
    /// Unlike a public scope restriction, this permits explicit finite policy overrides.
    package mutating func configure(_ requested: JSONLimits) throws {
        try checkpoint(); try requested.validate()
        guard trackAcceptedCapacities else { throw JSONFailure(.configuration, code: .invalidOperation) }
        limits = requested
        for metric in JSONResourceMetric.allCases where metric != .cancellationQuantum {
            try require(metric, max(used(metric), health.observed[metric.index]))
        }
        sinceCancellationCheck = 0
    }
    /// Only live ownership is refunded; work and lifetime admission remain monotonic.
    package mutating func release(_ bytes: UInt64) throws {
        guard bytes <= used(.retainedBytes) else { throw JSONFailure(.configuration, code: .invalidLimits) }
        if facts.schemaCompilation {
            guard bytes <= used(.compiledPlanBytes) else { throw JSONFailure(.configuration,code: .invalidLimits) }
            counters[JSONResourceMetric.compiledPlanBytes.index] = counters[JSONResourceMetric.compiledPlanBytes.index] - bytes
        }
        counters[JSONResourceMetric.retainedBytes.index] = counters[JSONResourceMetric.retainedBytes.index] - bytes
    }
    /// Release a completed record's ownership and reset per-record ceilings only.
    /// The caller supplies live chunk/outer-frame ownership still held by the iterator.
    package mutating func resetRecord(liveBytes: UInt64) throws {
        try checkpoint(); try require(.retainedBytes, liveBytes)
        let lifetime: [JSONResourceMetric] = [.totalInputBytes, .totalRecords, .totalWorkUnits, .totalScannedNodes]
        for metric in JSONResourceMetric.allCases where !lifetime.contains(metric) { try retire(metric) }
        counters[JSONResourceMetric.retainedBytes.index] = liveBytes
    }
    /// Patch checks each staged value independently; charged work remains cumulative.
    private mutating func retire(_ metric: JSONResourceMetric) throws {
        if metric != .retainedBytes && metric != .regexRetainedBytes {
            let (sum, overflow) = retired[metric.index].addingReportingOverflow(counters[metric.index])
            guard !overflow else { throw violation(metric, nil, overflow: true) }
            retired[metric.index] = sum
        }
        counters[metric.index] = 0
    }
    package mutating func resetValueBounds() throws {
        for metric: JSONResourceMetric in [.nodes, .aggregateTextBytes, .outputBytes, .inputBytes] { try retire(metric) }
    }
    package mutating func beginRegexSearch() throws { try retire(.regexSearchWorkUnits) }
    package mutating func releaseRegexState(_ bytes: UInt64) throws {
        guard bytes <= used(.regexRetainedBytes) else { throw JSONFailure(.configuration, code: .invalidLimits) }
        counters[JSONResourceMetric.regexRetainedBytes.index] = counters[JSONResourceMetric.regexRetainedBytes.index] - bytes
    }
    package mutating func releaseAnnotationState(_ bytes: UInt64) throws {
        guard bytes <= used(.annotationBytes) else { throw JSONFailure(.configuration, code: .invalidLimits) }
        counters[JSONResourceMetric.annotationBytes.index] = counters[JSONResourceMetric.annotationBytes.index] - bytes
    }
    /// Input is a per-document capacity. Retire its charged count into the same
    /// cumulative report; never reset work, retention, accepted history or health.
    package mutating func beginCompositionDocument() throws {
        try checkpoint()
        try retire(.inputBytes)
    }
    /// Composition-only completion owns a separate 49-slot report through handoff.
    /// Existing report entry points retain their original accounting semantics.
    package mutating func compositionStatistics() throws -> JSONOperationStatistics {
        // Version 1 composition receipt: 32 logical header bytes + 49 UInt64 slots.
        try retain(424)
        var report: [UInt64] = []
        report.reserveCapacity(JSONResourceMetric.allCases.count)
        for metric in JSONResourceMetric.allCases {
            try work()
            let (total, overflow) = counters[metric.index].addingReportingOverflow(retired[metric.index])
            guard !overflow else { throw violation(metric, nil, overflow: true) }
            report.append(total)
        }
        // The aggregate-work slot may precede the last copied slot. Charge and
        // publish the final count only after every copied counter is accounted.
        try work()
        let (work, overflow) = counters[JSONResourceMetric.workUnits.index]
            .addingReportingOverflow(retired[JSONResourceMetric.workUnits.index])
        guard !overflow else { throw violation(.workUnits, nil, overflow: true) }
        report[JSONResourceMetric.workUnits.index] = work
        try checkpoint()
        return .init(domain: domain, counters: report, peak: peak)
    }
    package func statistics() -> JSONOperationStatistics {
        var report = (0..<JSONResourceMetric.allCases.count).map { counters[$0] }
        for metric in JSONResourceMetric.allCases { report[metric.index] += retired[metric.index] }
        return .init(domain: domain, counters: report, peak: peak)
    }
}

/// What the meter's hot paths need to know about an operation domain.
private struct DomainFacts {
    let schemaCompilation: Bool
    let streaming: Bool
    /// The operation-domain work quota charged with core work, if any.
    let workQuota: JSONResourceMetric?
    /// Ledger index of `workQuota`, or -1.
    let workQuotaIndex: Int

    init(_ domain: JSONOperationDomain) {
        schemaCompilation = domain == .schemaCompilation
        streaming = domain == .streaming
        switch domain {
        case .schemaCompilation: workQuota = .compileWorkUnits
        case .schemaEvaluation: workQuota = .evaluationWorkUnits
        case .patch: workQuota = .patchWorkUnits
        case .streaming: workQuota = .totalWorkUnits
        default: workQuota = nil
        }
        workQuotaIndex = workQuota?.index ?? -1
    }
}

extension JSONResourceMetric {
    /// Capacities whose accepted maxima restrict() and configure() must replay.
    @inline(__always)
    fileprivate var isAcceptedCapacity: Bool {
        switch self {
        case .workUnits, .numericWorkUnits, .compileWorkUnits, .evaluationWorkUnits,
             .patchWorkUnits, .totalWorkUnits, .regexCompileWorkUnits,
             .regexSearchWorkUnits, .aggregateRegexWorkUnits, .retainedBytes,
             .regexRetainedBytes, .annotationBytes, .compiledPlanBytes: false
        default: true
        }
    }
}
