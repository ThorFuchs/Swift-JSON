// SPDX-License-Identifier: Apache-2.0
import JSON
@testable import JSONPath
import Testing

@Test func singularBracketGrammarIsNarrowerThanGeneralQueryGrammar() throws {
    for query in ["$[?@[ 0 ] == 1]", "$[?@['a' ] == 1]", "$[?@[0 ] == 1]",
                  "$[?@[ 'a'] == 1]", "$[?@ == $[\t0]]", "$[?@.a[0\r\n] == 1]",
                  "$[?length(@[ 0]) == 1]", "$[?match(@['a' ],'x')]", "$[?search(@,$[ 0 ])]"] {
        #expect(throws: JSONPathSyntaxFailure.self) { _ = try JSONPathCompiler.compile(query) }
    }
    let input = try JSONParser().parse(#"[[1],[2],[],[null]]"#)
    for (query, expected) in [("$[?@[0] == 1]", ["$[0]"]), ("$[?@ [0] == 1]", ["$[0]"]),
                               ("$[?@[ 0 ]]", ["$[0]", "$[1]", "$[3]"]),
                               ("$[?count(@[0 ]) == 1]", ["$[0]", "$[1]", "$[3]"]),
                               ("$[?value(@[ 0 ]) == null]", ["$[3]"])] {
        let plan = try JSONPathCompiler.compile(query).result
        #expect(try JSONPathEvaluator.evaluate(input, using: plan).result.map(\.normalizedPath) == expected)
    }
    let object = try JSONParser().parse(#"[{" a ":1},{" a ":2}]"#)
    let plan = try JSONPathCompiler.compile("$[?@[' a '] == 1]").result
    #expect(try JSONPathEvaluator.evaluate(object, using: plan).result.map(\.normalizedPath) == ["$[0]"])
    #expect(try JSONPathCompiler.compile("$[ 0 ]").result.segments.count == 1)
}
