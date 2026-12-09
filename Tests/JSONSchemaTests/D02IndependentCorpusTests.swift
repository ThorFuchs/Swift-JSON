// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import JSON
import JSONSchema

// D02 independently enumerates the pinned manifest and exact policy IDs.
// The existing Flag corpus tests and their selection remain untouched.
private let d02Root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let d02Suite = d02Root.appendingPathComponent("Tests/Fixtures/External/schema")
private let d02Commit = "5b0ee1613e45fcc2bddac00e07c19cd49b00d8a8"

private enum D02Category: String {
    case required, optional, formats
    init(file: String) {
        if file.contains("/optional/format/") { self = .formats }
        else if file.contains("/optional/") { self = .optional }
        else { self = .required }
    }
    var expectedCases: Int {
        switch self { case .required: 1301; case .optional: 125; case .formats: 874 }
    }
    var expectedGroups: Int {
        switch self { case .required: 384; case .optional: 42; case .formats: 28 }
    }
}

private struct D02GroupID: Hashable {
    let file: String
    let group: Int
}
private struct D02CaseID: Hashable {
    let group: D02GroupID
    let test: Int
}
private struct D02Annotation: Hashable {
    let instance: JSONKey
    let keyword: JSONKey
    let absolute: JSONKey?
    let value: JSON
}
private struct D02Mismatch: Error {
    let reason: String
}

private func d02Read(_ url: URL) throws -> JSON {
    try JSONParser().parse(Data(contentsOf: url))
}
private func d02GroupID(_ fields: JSONObject) throws -> D02GroupID {
    let file = try #require(fields["file"]?.stringValue)
    let group = try #require(fields["group"]?.numberValue)
    return .init(file: file, group: try group.integer(as: Int.self))
}

// Separate test oracle over the materialized public JSON, not the capture
// arena, renderer helpers, or implementation's semantic state.
private func d02Annotations(_ output: JSON, expected: Bool, collect: Bool) throws -> [D02Annotation: Int] {
    guard let root = output.objectValue,
          root["keywordLocation"] == .string(""),
          root["instanceLocation"] == .string(""),
          root["diagnosticsComplete"] == .boolean(true) else {
        throw D02Mismatch(reason: "invalid root coordinates or completeness")
    }
    var pending = [output]
    var annotations: [D02Annotation: Int] = [:]
    var errors = 0
    let childKey = expected ? "annotations" : "errors"
    let oppositeKey = expected ? "errors" : "annotations"
    while let next = pending.popLast() {
        guard let unit = next.objectValue,
              unit["valid"] == .boolean(expected),
              let instance = unit["instanceLocation"]?.stringValue,
              let keyword = unit["keywordLocation"]?.stringValue,
              let absolute = unit["absoluteKeywordLocation"]?.stringValue,
              !absolute.isEmpty, unit[oppositeKey] == nil else {
            throw D02Mismatch(reason: "wrong unit polarity, coordinates or child collection")
        }
        let children: [JSON]
        if let collection = unit[childKey] {
            guard let array = collection.arrayValue else {
                throw D02Mismatch(reason: "non-array child collection")
            }
            children = array
        } else { children = [] }
        if expected {
            guard unit["error"] == nil else { throw D02Mismatch(reason: "error in valid output") }
            if let value = unit["annotation"] {
                guard collect else { throw D02Mismatch(reason: "unrequested annotation") }
                let key = D02Annotation(instance: JSONKey(instance), keyword: JSONKey(keyword),
                                        absolute: JSONKey(absolute), value: value)
                annotations[key, default: 0] += 1
            }
        } else {
            guard unit["annotation"] == nil else { throw D02Mismatch(reason: "annotation in invalid output") }
            if let error = unit["error"] {
                guard let message = error.stringValue, !message.isEmpty else {
                    throw D02Mismatch(reason: "missing error text")
                }
                errors += 1
            } else if children.isEmpty {
                throw D02Mismatch(reason: "empty complete invalid unit")
            }
        }
        pending.append(contentsOf: children.reversed())
    }
    if !expected && errors == 0 { throw D02Mismatch(reason: "complete invalid result without error evidence") }
    return annotations
}

private func d02Check(_ instance: JSON, expected: Bool, plan: CompiledJSONSchema, format: Bool) throws {
    let flag = try JSONSchemaValidator(options: .init(formatAssertion: format, output: .flag))
        .validate(instance, against: plan)
    let basic = try JSONSchemaValidator(options: .init(formatAssertion: format, output: .basic, collectAnnotations: true))
        .validate(instance, against: plan)
    guard flag.isValid == expected, basic.isValid == expected, flag.diagnosticsComplete, basic.diagnosticsComplete else {
        throw D02Mismatch(reason: "legacy verdict or completeness differs from external oracle")
    }
    var expectedAnnotations: [D02Annotation: Int] = [:]
    if expected {
        for annotation in basic.annotations {
            let key = D02Annotation(instance: JSONKey(annotation.instanceLocation.string),
                                    keyword: JSONKey(annotation.keywordLocation.string),
                                    absolute: annotation.absoluteKeywordLocation.map { JSONKey($0.string) },
                                    value: annotation.value)
            expectedAnnotations[key, default: 0] += 1
        }
    }
    for collect in [false, true] {
        let options = JSONSchemaOptions(formatAssertion: format, output: collect ? .basic : .flag, collectAnnotations: collect)
        let result = try JSONSchemaValidator(options: options).validateDetailed(instance, against: plan)
        guard result.isValid == expected, result.diagnosticsComplete else {
            throw D02Mismatch(reason: "Detailed verdict or completeness differs from external oracle, collect=\(collect)")
        }
        let report = try result.outputWithReport()
        let annotations = try d02Annotations(report.result, expected: expected, collect: collect)
        guard annotations == (collect ? expectedAnnotations : [:]) else {
            throw D02Mismatch(reason: "annotation occurrence multiset differs, collect=\(collect)")
        }
        let bytes = try JSONWriter().write(report.result)
        guard report.statistics[.outputBytes] == UInt64(bytes.count) else {
            throw D02Mismatch(reason: "materialization byte accounting differs, collect=\(collect)")
        }
    }
}

@Test func d02PinnedRequiredDetailedCorpus() throws { try d02Run(.required) }
@Test func d02PinnedOptionalSemanticDetailedCorpus() throws { try d02Run(.optional) }
@Test func d02PinnedFormatDetailedCorpus() throws { try d02Run(.formats) }

private func d02Run(_ category: D02Category) throws {
    let manifest = try #require(d02Read(d02Suite.appendingPathComponent("manifest.json")).objectValue)
    let selection = try #require(d02Read(d02Root.appendingPathComponent("Tests/Fixtures/Schema/ResourceSelection.json")).objectValue)
    let policy = try #require(d02Read(d02Root.appendingPathComponent("Documentation/Qualification/Evidence/SchemaMilestone/schema-policy-exceptions.json")).objectValue)
    #expect(manifest["commit"]?.stringValue == d02Commit)
    #expect(selection["suite_commit"]?.stringValue == d02Commit)
    #expect(policy["suite_commit"]?.stringValue == d02Commit)
    #expect(manifest["expected_cases"] == 2337)
    #expect(policy["policy_cases"] == 37)

    var excluded: Set<D02CaseID> = []
    for item in try #require(policy["cases"]?.arrayValue) {
        let fields = try #require(item.objectValue)
        let index = try #require(fields["test"]?.numberValue)
        let id = D02CaseID(group: try d02GroupID(fields), test: try index.integer(as: Int.self))
        #expect(excluded.insert(id).inserted)
    }
    #expect(excluded.count == 37)
    var resources: [D02GroupID: [JSON]] = [:]
    for item in try #require(selection["groups"]?.arrayValue) {
        let fields = try #require(item.objectValue)
        let id = try d02GroupID(fields)
        let paths = try #require(fields["resources"]?.arrayValue)
        #expect(resources.updateValue(paths, forKey: id) == nil)
    }

    var files: [String] = []
    var fileIDs: Set<String> = []
    for item in try #require(manifest["files"]?.arrayValue) {
        let fields = try #require(item.objectValue)
        let file = try #require(fields["path"]?.stringValue)
        if file.hasPrefix("tests/draft2020-12/"), file.hasSuffix(".json"), D02Category(file: file) == category {
            #expect(fileIDs.insert(file).inserted)
            files.append(file)
        }
    }

    var seenGroups: Set<D02GroupID> = [], seenCases: Set<D02CaseID> = [], seenExcluded: Set<D02CaseID> = []
    var compiled = 0, observed = 0, completed = 0, mismatches = 0, operational = 0
    for file in files.sorted() {
        let groups = try #require(d02Read(d02Suite.appendingPathComponent(file)).arrayValue)
        for (groupIndex, groupValue) in groups.enumerated() {
            let groupID = D02GroupID(file: file, group: groupIndex)
            #expect(seenGroups.insert(groupID).inserted)
            let group = try #require(groupValue.objectValue)
            let tests = try #require(group["tests"]?.arrayValue)
            let paths = try #require(resources[groupID])
            var admitted: [(Int, JSON)] = []
            for (index, test) in tests.enumerated() {
                let id = D02CaseID(group: groupID, test: index)
                #expect(seenCases.insert(id).inserted)
                if excluded.contains(id) { #expect(seenExcluded.insert(id).inserted) }
                else { admitted.append((index, test)) }
            }
            if admitted.isEmpty { continue }
            observed += admitted.count
            let plan: CompiledJSONSchema
            do {
                var documents: [JSONSchemaDocument] = []
                for resource in paths {
                    let path = try #require(resource.stringValue)
                    guard path.hasPrefix("remotes/") else { throw D02Mismatch(reason: "non-remote registry selection") }
                    documents.append(try JSONSchemaDocument(d02Read(d02Suite.appendingPathComponent(path)),
                        retrievalURI: JSONSchemaURI("http://localhost:1234/" + path.dropFirst("remotes/".count))))
                }
                let schema = try #require(group["schema"])
                plan = try JSONSchemaCompiler().compile(JSONSchemaDocument(schema), registry: JSONSchemaRegistry(documents: documents))
                compiled += 1
            } catch {
                operational += admitted.count
                Issue.record("D02 compilation error \(file):\(groupIndex): \(error)")
                continue
            }
            for (index, item) in admitted {
                let fields = try #require(item.objectValue)
                let instance = try #require(fields["data"])
                let expected = try #require(fields["valid"]?.booleanValue)
                let id = "\(file):\(groupIndex):\(index)"
                do {
                    try d02Check(instance, expected: expected, plan: plan, format: category == .formats)
                    completed += 1
                } catch let mismatch as D02Mismatch {
                    mismatches += 1
                    Issue.record("D02 mismatch \(id): \(mismatch.reason)")
                } catch {
                    operational += 1
                    Issue.record("D02 operational failure \(id): \(error)")
                }
            }
        }
    }
    #expect(seenGroups == Set(resources.keys.filter { D02Category(file: $0.file) == category }))
    #expect(seenExcluded == Set(excluded.filter { D02Category(file: $0.group.file) == category }))
    #expect(seenCases.count == observed + seenExcluded.count)
    #expect(observed == category.expectedCases)
    #expect(compiled == category.expectedGroups)
    #expect(completed + mismatches + operational == observed)
    print("D02_CORPUS_RECEIPT category=\(category.rawValue) observed=\(observed) completed=\(completed) mismatches=\(mismatches) operational=\(operational) excluded=\(seenExcluded.count) groups=\(compiled) evaluations_per_completed_case=4 outputs_per_completed_case=2")
    #expect(completed == observed && mismatches == 0 && operational == 0)
}
