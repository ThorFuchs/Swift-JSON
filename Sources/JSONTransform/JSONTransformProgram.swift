// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONFilterRuntime

/// An immutable, checked-Sendable compiled program in the existing query dialect.
///
/// No input source, mutable invocation, file or process state is captured. This
/// provisional extraction API uses the same compiler and VM as `swift-json query`.
public struct JSONTransformProgram: Sendable {
    let program: FilterProgram
    let planReservation: UInt64
    let variables: Set<String>

    /// Compiles explicit source using finite native and transform limits.
    /// - Parameters:
    ///   - source: Query source in the documented jq-inspired subset.
    ///   - variables: ASCII identifiers supplied by each invocation, without `$` prefixes.
    ///   - limits: Finite compilation policy; execution has its own bounded scope.
    /// - Throws: Typed compilation, configuration, resource or cancellation failure.
    public static func compile(_ source: String, variables: Set<String> = [],
                               limits: JSONTransformLimits = .init()) throws -> Self {
        do {
            var context = try TransformRuntimeContext(limits: limits.runtime)
            return try compileValidated(source, variables: variables, context: &context)
        } catch { throw JSONTransformFailure.classify(error) }
    }

    /// Compiles with the same compiler and returns actual successful native work.
    /// Compilation is independent of later execution. Statistics are data, not a
    /// selection-completion witness or a charge for caller-owned work.
    /// - Parameters:
    ///   - source: Exact query source in the existing dialect.
    ///   - variables: Declared ASCII names without dollar prefixes.
    ///   - limits: Finite compilation policy shared by validation and compilation.
    ///   - statistics: Receives the charged counts when the operation succeeds; unchanged on failure.
    /// - Returns: The immutable program and this compilation's native statistics.
    /// - Throws: The same typed compilation, configuration and operational failures as compile.
    public static func compile(_ source: String, variables: Set<String> = [],
                                         limits: JSONTransformLimits = .init(), statistics: inout JSONOperationStatistics) throws -> Self {
        let report = try Self.compileReport(source, variables: variables, limits: limits)
        statistics = report.statistics
        return report.result
    }
    /// Compiles with the same compiler and returns actual successful native work.
    /// Compilation is independent of later execution. Statistics are data, not a
    /// selection-completion witness or a charge for caller-owned work.
    /// - Parameters:
    ///   - source: Exact query source in the existing dialect.
    ///   - variables: Declared ASCII names without dollar prefixes.
    ///   - limits: Finite compilation policy shared by validation and compilation.
    /// - Returns: The immutable program and this compilation's native statistics.
    /// - Throws: The same typed compilation, configuration and operational failures as compile.
    package static func compileReport(_ source: String, variables: Set<String> = [],
                                         limits: JSONTransformLimits = .init()) throws -> JSONOperationReport<Self> {
        do {
            var context = try TransformRuntimeContext(limits: limits.runtime)
            let result = try compileValidated(source, variables: variables, context: &context)
            return .init(result: result, statistics: context.meter.statistics())
        } catch { throw JSONTransformFailure.classify(error) }
    }

    static func compileValidated(_ source: String, variables: Set<String>,
                                 context: inout TransformRuntimeContext) throws -> Self {
            for name in variables {
                try context.charge(.bindings)
                try JSONAdmission.text(name, key: true, meter: &context.meter, owned: true)
                var first = true
                for byte in name.utf8 {
                    try context.work()
                    let letter = byte == 95 || (65...90).contains(byte) || (97...122).contains(byte)
                    guard letter || (!first && (48...57).contains(byte)) else {
                        throw JSONTransformFailure(.configuration, "invalidVariableName")
                    }
                    first = false
                }
                guard !first else { throw JSONTransformFailure(.configuration, "invalidVariableName") }
            }
            let program = try FilterCompiler.compile(source, variables: variables, context: &context)
            return .init(program: program, planReservation: context.meter.used(.retainedBytes), variables: variables)
    }

    /// Runs a synchronous, invocation-owned guarded pull scope.
    ///
    /// A present null result is distinct from EOF. Copies of the execution handle share one cumulative ledger. The scope releases frames,
    /// provider and owned bindings on exit. Extracted JSON copies become caller
    /// storage; keep the output handle alive while using its accounted alias.
    /// A caught operational failure still prevents successful scope completion.
    /// - Parameters:
    ///   - input: Exact native root, admitted under this invocation's limits.
    ///   - bindings: Exact values for precisely the declared variable names.
    ///   - limits: Finite cumulative invocation policy.
    ///   - source: Optional host callback for `input`/`inputs`; no ambient I/O.
    ///   - body: Synchronous caller work pulling ordered zero/one/many outputs.
    /// - Throws: Typed operational or uncaught language failure, or the unchanged caller body error.
    public func withExecution<Result>(input: JSON, bindings: [String: JSON] = [:],
                                      limits: JSONTransformLimits = .init(),
                                      source: (() throws -> JSON?)? = nil,
                                      _ body: (JSONTransformExecution) throws -> Result) throws -> JSONOperationReport<Result> {
        let execution = try JSONTransformExecution.make(plan: self, input: input, bindings: bindings, limits: limits, source: source)
        let result: Result
        do { result = try body(execution) }
        catch {
            // Caller callback errors keep their identity. Cleanup cannot replace
            // the originating failure or reopen the operation ledger.
            do { try execution.close() } catch { execution.recordCleanupFailure(error) }
            throw error
        }
        do {
            try execution.checkCompletion()
            try execution.close()
            return .init(result: result, statistics: execution.statistics)
        } catch {
            let failure = JSONTransformFailure.classify(error)
            do { try execution.close() } catch { execution.recordCleanupFailure(error) }
            throw failure
        }
    }

    /// Collects every output in order and returns only after evaluation reaches EOF.
    /// Existing result, collection-slot, retained-byte and work limits apply to all
    /// staged handles on the same invocation ledger. A failed operation returns no
    /// successful prefix. Returned handles preserve their source leases; JSON copied
    /// out of them is caller-owned. Provider side effects are not rolled back.
    /// - Parameters:
    ///   - input: Exact root admitted once in this invocation.
    ///   - bindings: Values for the declared variable names.
    ///   - limits: Finite policy, including `results`, `collectionValues` and `retainedBytes`.
    ///   - source: Optional synchronous caller-owned input provider.
    /// - Returns: Complete ordered output handles and cumulative statistics.
    /// - Throws: Typed transform failure, including resource exhaustion or cancellation.
    public func collectComplete(input: JSON, bindings: [String: JSON] = [:],
                                limits: JSONTransformLimits = .init(),
                                source: (() throws -> JSON?)? = nil) throws -> JSONOperationReport<[JSONTransformOutput]> {
        try withExecution(input: input, bindings: bindings, limits: limits, source: source) {
            try $0.collectComplete()
        }
    }

    /// Compiles on the CLI host's existing cumulative context; no fresh meter.
    package static func compileAccounted(_ source: String, variables: Set<String>,
                                         context: inout TransformRuntimeContext) throws -> Self {
        let program = try FilterCompiler.compile(source, variables: variables, context: &context)
        return .init(program: program, planReservation: 0, variables: variables)
    }
    /// Starts the same VM while borrowing the CLI job's accounting and leases.
    package func makeAccountedExecution(input: FilterYield, bindings: [String: FilterYield],
                                       context: inout TransformRuntimeContext) throws -> FilterVM {
        try FilterVM(program: program, input: input, bindings: bindings, context: &context)
    }
}
