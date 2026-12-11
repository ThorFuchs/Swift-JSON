// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONTransform

struct WitnessFailure: Error {}
func expect(_ condition: Bool) throws { guard condition else { throw WitnessFailure() } }
let program = try JSONTransformProgram.compile(".[] | .amount")
let input = try JSON.parse(#"[{"amount":1},{"amount":2}]"#)
let output = try program.withExecution(input: input) { execution in
    var values: [JSON] = []
    while let next = try execution.next() { values.append(next.value) }
    return values
}
try expect(output.result == [1, 2])
print("DX-A transform-output PASS")
