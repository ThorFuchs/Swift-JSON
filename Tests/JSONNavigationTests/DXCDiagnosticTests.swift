// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONNavigation
import Testing

@Test func dxcTraversalDiagnosticDistinguishesCapacityAndAmbiguity() throws {
    let a = try JSONTraversalFailure.collectionLimitExceeded(limit: 1).structuredDiagnostic()
    #expect(a.family == "JSONTraversalFailure" && a.resourceLimit == 1 && a.code == "collectionLimitExceeded")
    let b = try JSONTraversalFailure.ambiguousRoots(first: 0, second: 1).structuredDiagnostic()
    #expect(b.code == "ambiguousRoots" && b.resourceLimit == nil && b.typedLocation == nil)
}
