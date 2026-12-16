// SPDX-License-Identifier: Apache-2.0
import Testing
import Foundation
@testable import JSON

private let jsonc = JSONParser(options: .init(syntax: .jsonc))

/// Parses with both complete-input parsers and requires identical results or failures.
private func both(_ text: String, syntax: JSONSyntax = .jsonc) throws -> JSON {
    let parser = JSONParser(options: .init(syntax: syntax))
    let bytes = Array(text.utf8)
    var tokenMeter = try JSONWorkMeter(limits: .balanced, domain: .parsing)
    let reference: Result<JSON, JSONFailure>
    do { reference = .success(try parser.parseWithTokenMachine(bytes, meter: &tokenMeter)) }
    catch let failure as JSONFailure { reference = .failure(failure) }
    do {
        let value = try parser.parse(bytes)
        #expect(reference == .success(value), "\(text)")
        return value
    } catch let failure as JSONFailure {
        #expect(reference == .failure(failure), "\(text)")
        throw failure
    }
}

private func failure(_ text: String, syntax: JSONSyntax = .jsonc) -> JSONFailure? {
    do { _ = try both(text, syntax: syntax); return nil } catch { return error as? JSONFailure }
}

@Test func jsoncParsesConfigurationFilesWithCommentsAndTrailingCommas() throws {
    let text = """
    // tsconfig.json
    {
      /* Visit https://aka.ms/tsconfig */
      "compilerOptions": {
        "target": "es2022", // language level
        "strict": true,
        "paths": { "@app/*": ["src/*",], },
      },
      "include": ["src/**/*.ts", "tests",],
    }
    // end
    """
    let value = try both(text)
    let expected = try JSONParser().parse(#"{"compilerOptions":{"target":"es2022","strict":true,"paths":{"@app/*":["src/*"]}},"include":["src/**/*.ts","tests"]}"#)
    #expect(value == expected)
    // Comment markers inside strings are text, never comments.
    #expect(try both(#"["//not", "/*a*/", "*/"] // tail"#) == JSONParser().parse(#"["//not","/*a*/","*/"]"#))
    // CR and CRLF end line comments; comments may touch tokens on both sides.
    #expect(try both("[1,// one\r2,//two\r\n3/*x*/,/**/4/***/]") == JSONParser().parse("[1,2,3,4]"))
    // A line comment may end the input; comment text is any valid UTF-8.
    #expect(try both("{\"a\":null}// ü € 𝄞") == JSONParser().parse(#"{"a":null}"#))
    #expect(try both("/* ** / * */ 7 /*/ still comment */") == JSONParser().parse("7"))
    #expect(try both("[]  ") == JSONParser().parse("[]"))
}

@Test func jsoncSyntaxIsOptInAndStrictParsingIsUnchanged() throws {
    for text in ["// x\n1", "1 /* x */", "[1,]", "{\"a\":1,}", "[1/**/]"] {
        #expect(failure(text, syntax: .strict)?.code == .invalidSyntax, "\(text)")
    }
    let commentsOnly = JSONSyntax(allowsComments: true)
    #expect(try both("[1 /* c */]", syntax: commentsOnly) == JSONParser().parse("[1]"))
    #expect(failure("[1,]", syntax: commentsOnly)?.code == .invalidSyntax)
    let commasOnly = JSONSyntax(allowsTrailingCommas: true)
    #expect(try both("[1,]", syntax: commasOnly) == JSONParser().parse("[1]"))
    #expect(failure("[1]//", syntax: commasOnly)?.code == .invalidSyntax)
    #expect(JSONParsingOptions().syntax == .strict && JSONSyntax.jsonc.allowsComments && JSONSyntax.jsonc.allowsTrailingCommas)
}

@Test func jsoncRejectsMalformedCommentsAndCommasAtExactOffsets() throws {
    let cases: [(String, JSONFailure.Code, UInt64)] = [
        ("[1, /* open", .unterminatedComment, 4),
        ("/*/", .unterminatedComment, 0),
        ("1 / 2", .invalidSyntax, 2),
        ("[1 /x]", .invalidSyntax, 3),
        ("/* a */ */", .invalidSyntax, 8),
        ("1/**/2", .trailingData, 5),
        ("[,]", .invalidSyntax, 1),
        ("{,}", .invalidSyntax, 1),
        ("[1,,]", .invalidSyntax, 3),
        ("{\"a\":1,,}", .invalidSyntax, 7),
        ("{\"a\",}", .invalidSyntax, 4),
        ("{\"a\":}", .invalidSyntax, 5),
        ("[1,] ,", .invalidSyntax, 5),
        ("// only a comment", .unexpectedEOF, 17),
        ("/* c */", .unexpectedEOF, 7),
    ]
    for (text, code, offset) in cases {
        let error = failure(text)
        #expect(error?.code == code, "\(text): \(String(describing: error))")
        #expect(error?.location?.byteOffset == offset, "\(text): \(String(describing: error?.location))")
    }
    // Comment text is validated UTF-8 like string text.
    for bytes: [UInt8] in [[47, 47, 0xFF], [47, 42, 0xC0, 0x80, 42, 47, 49], [47, 42, 0xED, 0xA0, 0x80, 42, 47, 49]] {
        #expect(throws: JSONFailure.self) { try jsonc.parse(bytes) }
    }
    #expect(throws: JSONFailure.self) { try jsonc.parse([49, 47, 47, 0xE2, 0x82]) }
}

@Test func jsoncReachesDocumentsCodableAndOperationLimits() throws {
    let text = "{\n  // name\n  \"name\": \"Ada\", /* born */ \"year\": 1815,\n}"
    let document = try jsonc.parseDocument(Data(text.utf8))
    #expect(document.root == (try JSONParser().parse(#"{"name":"Ada","year":1815}"#)))
    let span = try #require(try document.sourceMap?.span(at: [.key("year")]))
    #expect(span.start == UInt64(Array(text.utf8).firstIndex(of: 49)!) && span.end == span.start + 4)

    struct Person: Decodable, Equatable { var name: String; var year: Int }
    #expect(try jsonc.decode(Person.self, from: Data(text.utf8)) == Person(name: "Ada", year: 1815))
    #expect(throws: JSONFailure.self) { try JSONParser().decode(Person.self, from: Data(text.utf8)) }

    // Comments count as input bytes; nesting limits still apply through trailing commas.
    var limits = JSONLimits.balanced
    limits[.inputBytes] = 10
    #expect(throws: JSONFailure.self) {
        try JSONParser(options: .init(limits: limits, syntax: .jsonc)).parse("1 /* padding */")
    }
    limits = .balanced; limits[.maxDepth] = 1
    #expect(throws: JSONFailure.self) {
        try JSONParser(options: .init(limits: limits, syntax: .jsonc)).parse("[[1,],]")
    }
}
