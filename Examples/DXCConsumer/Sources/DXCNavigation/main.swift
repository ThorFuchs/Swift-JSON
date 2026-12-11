// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONNavigation

let d = try JSONTraversalFailure.collectionLimitExceeded(limit: 2).structuredDiagnostic()
precondition(d.family == "JSONTraversalFailure" && d.resourceLimit == 2 && d.code == "collectionLimitExceeded")
print("DXC Navigation PASS")
