// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSON
import JSONInspection

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }

let document = try JSONParser().parseDocument(Data(#"{"users":[{"id":"a","friend":{"collection":"users","id":"b"}},{"id":"b","friend":null}]}"#.utf8))
let profile = JSONStoreProfile(version: .v1, collectionsAt: [], collections: [
    .init(name: "users", recordsAt: [.key("users")], idKey: "id", referenceFields: [
        .init(key: "friend", presence: .required, nullable: true)])
], references: .strict(marker: .v1))
let store = try JSONStoreBuilder(document: document, profile: profile).build().result
if let first = try store.lookup(collection: "users", id: "a").result {
    let closure = try store.follow(from: first)
    let values = try store.values(at: closure.result).result
    try expect(values.count == 2)
    try expect(values[0].objectValue?["id"] == .string("a"))
    try expect(values[1].objectValue?["id"] == .string("b"))
} else { throw WitnessFailure() }
print("DX-A inspection-store PASS")
