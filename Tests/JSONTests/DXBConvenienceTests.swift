// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import Testing

private func dxbCoreFailure<T>(_ body: () throws -> T) throws -> JSONFailure? {
    do { _ = try body(); return nil }
    catch let failure as JSONFailure { return failure }
}

@Test func dxbParseReportsPreserveRepresentationsAndOldMethodReference() throws {
    let parser = JSONParser()
    // Unannotated legacy reference deliberately guards source compatibility.
    let bytesReport = parser.parseWithReport
    let text = #"{"é":1,"e\u0301":2,"n":9007199254740993,"z":-0.00e2}"#
    let bytes = Array(text.utf8)
    let padded = Data([0] + bytes + [0])
    let slice = padded[1..<(padded.count - 1)]
    let original = try bytesReport(bytes)
    let fromText = try parser.parseTextWithReport(text)
    let fromData = try parser.parseDataWithReport(slice)
    #expect(fromText.result == original.result && fromData.result == original.result)
    #expect(try parser.parse(text) == fromText.result)
    #expect(try parser.parse(slice) == fromData.result)
    #expect(fromText.statistics == fromData.statistics)
    #expect(fromText.statistics[.workUnits] == original.statistics[.workUnits] + UInt64(bytes.count))
    #expect(fromText.statistics.peakLogicalRetainedBytes == original.statistics.peakLogicalRetainedBytes + UInt64(bytes.count))
    let writer = JSONWriter(options: .init(numberStyle: .preserved))
    #expect(try writer.writeString(fromText.result) == writer.writeString(original.result))
    #expect(try parser.parseWithReport([49]).result == 1)
    #expect(throws: JSONFailure.self) { try parser.parseWithReport([]) }
}

@Test func dxbParseReportBoundariesAndFailureIdentity() throws {
    let text = #"{"x":[1,null,"é"]}"#
    let data = Data(text.utf8)
    let full = try JSONParser().parseTextWithReport(text)
    for (metric, amount) in [(JSONResourceMetric.inputBytes, UInt64(data.count)),
                             (.workUnits, full.statistics[.workUnits]),
                             (.retainedBytes, full.statistics.peakLogicalRetainedBytes)] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        let exact = JSONParser(options: .init(limits: limits))
        #expect(try exact.parseTextWithReport(text).statistics == full.statistics)
        #expect(try exact.parseDataWithReport(data).statistics == full.statistics)
        limits[metric] -= 1
        let short = JSONParser(options: .init(limits: limits))
        let plainText = try dxbCoreFailure { try short.parse(text) }
        let plainData = try dxbCoreFailure { try short.parse(data) }
        #expect(plainText?.resource?.metric == metric && plainData?.resource?.metric == metric)
        #expect(try dxbCoreFailure { try short.parseTextWithReport(text) } == plainText)
        #expect(try dxbCoreFailure { try short.parseDataWithReport(data) } == plainData)
    }
    for bad in ["", "1 2", #"{"a":0,"\u0061":2}"#, #""\uD800""#] {
        let parser = JSONParser()
        let failure = try dxbCoreFailure { try parser.parse(bad) }
        #expect(failure != nil)
        #expect(try dxbCoreFailure { try parser.parseTextWithReport(bad) } == failure)
    }
    let malformed = Data([0x22, 0xff, 0x22])
    let failure = try dxbCoreFailure { try JSONParser().parse(malformed) }
    #expect(failure != nil)
    #expect(try dxbCoreFailure { try JSONParser().parseDataWithReport(malformed) } == failure)
}

@Test func dxbDocumentReportPreservesLabelBytesTypedSpansAndCaps() throws {
    let bytes = Data(#"{"0":[null,1],"é":true}"#.utf8)
    let parser = JSONParser()
    let label = "source-🐴"
    let plain = try parser.parseDocument(bytes, source: label)
    let report = try parser.parseDocumentWithReport(bytes, source: label)
    let mapped = report.result
    #expect(mapped.root == plain.root && mapped.source == label && mapped.sourceBytes == bytes)
    let expected = try #require(plain.sourceMap)
    let actual = try #require(mapped.sourceMap)
    #expect(actual.entries.count == expected.entries.count)
    #expect(actual.entries.map(\.path) == expected.entries.map(\.path))
    #expect(actual.entries.map(\.span) == expected.entries.map(\.span))
    for (a,b) in zip(actual.entries, expected.entries) { #expect(a.kind == b.kind) }
    let childSpan = try actual.span(at: [.key("0"), .index(0)])
    let child = try #require(childSpan)
    #expect(Data(bytes[Int(child.start)..<Int(child.end)]) == Data("null".utf8))
    #expect(try parser.parseDocumentWithReport(bytes, source: nil).result.source == nil)
    for (metric, amount) in [(JSONResourceMetric.workUnits, report.statistics[.workUnits]),
                             (.retainedBytes, report.statistics.peakLogicalRetainedBytes),
                             (.sourceMapEntries, UInt64(actual.entries.count))] {
        #expect(amount > 0)
        var limits = JSONLimits.balanced; limits[metric] = amount
        let exact = JSONParser(options: .init(limits: limits))
        #expect(try exact.parseDocumentWithReport(bytes, source: label).statistics == report.statistics)
        limits[metric] -= 1
        let short = JSONParser(options: .init(limits: limits))
        let failure = try dxbCoreFailure { try short.parseDocument(bytes, source: label) }
        #expect(failure?.resource?.metric == metric)
        #expect(try dxbCoreFailure { try short.parseDocumentWithReport(bytes, source: label) } == failure)
    }
    let malformed = Data("[1,".utf8)
    let failure = try dxbCoreFailure { try parser.parseDocument(malformed, source: label) }
    #expect(failure != nil)
    #expect(try dxbCoreFailure { try parser.parseDocumentWithReport(malformed, source: label) } == failure)
}

@Test func dxbStringWriterReportPreservesBytesPoliciesAndCaps() throws {
    let root = try JSON.parse(#"{"z":-0.00e2,"a":"é","n":9007199254740993}"#)
    for options in [JSONWritingOptions(), .init(indentation: 2, keyOrder: .scalar, numberStyle: .preserved),
                    .init(indentation: 1, indentationUnit: .tabs)] {
        let writer = JSONWriter(options: options)
        let report = try writer.writeStringWithReport(root)
        let data = try writer.writeWithReport(root)
        #expect(try writer.writeString(root) == report.result)
        #expect(Data(report.result.utf8) == data.result)
        #expect(report.statistics == data.statistics)
        #expect(report.statistics[.outputBytes] == UInt64(report.result.utf8.count))
        for (metric, amount) in [(JSONResourceMetric.workUnits, report.statistics[.workUnits]),
                                 (.retainedBytes, report.statistics.peakLogicalRetainedBytes),
                                 (.outputBytes, report.statistics[.outputBytes])] {
            #expect(amount > 0)
            var policy = options; policy.limits[metric] = amount
            #expect(try JSONWriter(options: policy).writeStringWithReport(root).statistics == report.statistics)
            policy.limits[metric] -= 1
            let short = JSONWriter(options: policy)
            let failure = try dxbCoreFailure { try short.writeString(root) }
            #expect(failure?.resource?.metric == metric)
            #expect(try dxbCoreFailure { try short.writeStringWithReport(root) } == failure)
        }
    }
    var options = JSONWritingOptions(numberStyle: .preserved)
    options.writesPlainConstructedIntegers = true
    let integer: JSON = 9007199254740993
    #expect(try JSONWriter(options: options).writeStringWithReport(integer).result == "9007199254740993")
    let invalid = JSONWriter(options: .init(indentation: 9))
    let failure = try dxbCoreFailure { try invalid.writeString(root) }
    #expect(failure?.category == .configuration)
    #expect(try dxbCoreFailure { try invalid.writeStringWithReport(root) } == failure)
}

@Test func dxbSharedCodecReportsCancellationAndIndependentReuse() async throws {
    let parser = JSONParser(), writer = JSONWriter()
    let text = #"{"a":[null,42]}"#, data = Data(text.utf8)
    let baseline = try parser.parseTextWithReport(text)
    let output = try writer.writeStringWithReport(baseline.result)
    var invalid = JSONLimits.balanced
    invalid[.cancellationQuantum] = 0
    let invalidParser = JSONParser(options: .init(limits: invalid))
    #expect(try dxbCoreFailure { try invalidParser.parseTextWithReport(text) }?.code == .invalidLimits)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        #expect(throws: CancellationError.self) { try parser.parseTextWithReport(text) }
        #expect(throws: CancellationError.self) { try invalidParser.parseTextWithReport(text) }
        #expect(throws: CancellationError.self) { try parser.parseDataWithReport(data) }
        #expect(throws: CancellationError.self) { try parser.parseDocumentWithReport(data) }
        #expect(throws: CancellationError.self) { try writer.writeStringWithReport(baseline.result) }
    }
    await cancelled.value
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<4 {
            group.addTask {
                let a = try parser.parseDataWithReport(data)
                let b = try writer.writeStringWithReport(a.result)
                return a.statistics == baseline.statistics && b.statistics == output.statistics && b.result == output.result
            }
        }
        for try await same in group { #expect(same) }
    }
}
