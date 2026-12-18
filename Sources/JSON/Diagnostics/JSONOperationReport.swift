// SPDX-License-Identifier: Apache-2.0
/// A successful operation result paired with versioned resource accounting.
///
/// Reports contain no clocks or payloads in their statistics. A report is Sendable
/// when its result is Sendable. A thrown operation produces no successful report.
public struct JSONOperationReport<Result> {
    /// The successful operation result.
    public let result: Result
    /// Versioned accounting for the completed operation or cumulative stream lifetime.
    public let statistics: JSONOperationStatistics
    /// Pairs a successful result with its already recorded accounting.
    ///
    /// - Parameters:
    ///   - result: The successful operation result.
    ///   - statistics: Already recorded successful operation accounting.
    public init(result: Result, statistics: JSONOperationStatistics) {
        self.result = result; self.statistics = statistics
    }
}
extension JSONOperationReport: Sendable where Result: Sendable {}
extension JSONOperationReport {
    /// Runs one operation that takes a `statistics:` argument and pairs its result with them.
    ///
    /// ```swift
    /// let report = try JSONOperationReport.collecting { statistics in
    ///     try patch.applying(to: document, statistics: &statistics)
    /// }
    /// ```
    /// - Parameter operation: The operation; it receives the statistics to fill.
    /// - Throws: Whatever the operation throws; no report is produced on failure.
    public static func collecting(_ operation: (inout JSONOperationStatistics) throws -> Result) rethrows -> Self {
        var statistics = JSONOperationStatistics()
        let result = try operation(&statistics)
        return .init(result: result, statistics: statistics)
    }
    /// Runs one asynchronous operation that takes a `statistics:` argument and pairs its result with them.
    ///
    /// - Parameters:
    ///   - isolation: The caller's isolation, inherited by the operation.
    ///   - operation: The operation; it receives the statistics to fill.
    /// - Throws: Whatever the operation throws; no report is produced on failure.
    public static func collecting(isolation: isolated (any Actor)? = #isolation,
                                  _ operation: (inout JSONOperationStatistics) async throws -> Result) async rethrows -> Self {
        var statistics = JSONOperationStatistics()
        let result = try await operation(&statistics)
        return .init(result: result, statistics: statistics)
    }
}
