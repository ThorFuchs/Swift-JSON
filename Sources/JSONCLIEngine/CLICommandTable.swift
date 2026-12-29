// SPDX-License-Identifier: Apache-2.0

/// What an option or operand takes. Shared by the argument parser, `capabilities`
/// and the shell completions.
package enum CLIValueKind: Sendable, Equatable {
    /// One of a fixed set of words.
    case choice([String])
    /// An integer within fixed bounds.
    case integer(ClosedRange<Int>)
    /// A nonnegative decimal integer.
    case count
    /// A file name; `-` is standard input where an input is read.
    case path
    /// Free text, named after what it means, such as `POINTER`.
    case text(String)
    /// `URI=PATH`: an offline schema resource.
    case resource
}

extension CLIValueKind {
    /// Every accepted word, when there are few enough to list.
    package var words: [String]? {
        switch self {
        case .choice(let words): words
        case .integer(let range): range.map(String.init)
        case .count, .path, .text, .resource: nil
        }
    }
    package func accepts(_ value: String) -> Bool {
        switch self {
        case .choice(let words): words.contains(value)
        case .integer(let range): Int(value).map(range.contains) == true
        case .count, .path, .text, .resource: true   // Checked by the command itself.
        }
    }
}

/// One option of a command.
package struct CLIOption: Sendable {
    package enum Takes: Sendable, Equatable {
        case nothing
        case value(CLIValueKind)
        /// A variable name followed by a second argument.
        case binding(CLIValueKind)
        /// Every argument that follows, whatever it looks like.
        case remainingArguments
    }
    package let name: String
    package let takes: Takes
    package let summary: String
    package var short: Character?
    package var alias: String?
    /// The default a reader sees; `nil` when leaving the option out means "off" or "none".
    package var standard: String?
    package var repeats = false
    /// The first words of the forms that accept the option; `nil` for all forms.
    package var forms: [String]?
    /// The usage code for a value outside the choices or bounds.
    package var invalidValue = "invalidOptionValue"
}

/// One positional argument.
package struct CLIOperand: Sendable {
    package let name: String
    package let kind: CLIValueKind
    package var required = false
    package var repeats = false
}

/// One way to call a command: the words after its name, then operands.
package struct CLIForm: Sendable {
    package var words: [String] = []
    package let operands: [CLIOperand]
}

package struct CLICommand: Sendable {
    package let name: String
    package let summary: String
    /// Names in the `features` list of `--version --json`.
    package let features: [String]
    package let forms: [CLIForm]
    package let options: [CLIOption]
    /// The command line shown in the command list, after the name.
    package var usage = ""

    package func option(_ name: String) -> CLIOption? {
        options.first { $0.name == name || $0.alias == name } ?? CLICommandTable.commonOptions.first { $0.name == name }
    }
    package func option(short: Character) -> CLIOption? {
        options.first { $0.short == short } ?? CLICommandTable.commonOptions.first { $0.short == short }
    }
}

/// The command contract of this build. ``CLIArguments`` accepts exactly these names;
/// `help`, `capabilities --json`, `--version --json` and the shell completions are
/// written from the same entries, so they cannot disagree with the parser.
package enum CLICommandTable {
    package static func command(_ name: String) -> CLICommand? { commands.first { $0.name == name } }

    package static let commonOptions: [CLIOption] = [
        .init(name: "limits", takes: .value(.choice(["conservative", "balanced", "offline"])), summary: "Finite resource profile", standard: "balanced", invalidValue: "invalidProfile"),
        .init(name: "limits-file", takes: .value(.path), summary: "Version 1 overrides of single limits"),
        .init(name: "output", takes: .value(.path), summary: "Install the output at this path after success"),
        .init(name: "overwrite", takes: .nothing, summary: "Replace an existing output file"),
        .init(name: "diagnostics", takes: .value(.choice(["human", "json"])), summary: "Diagnostics format on stderr", standard: "human", invalidValue: "invalidDiagnostics"),
        .init(name: "report", takes: .value(.choice(["none", "json"])), summary: "Resource report on stderr", standard: "none", invalidValue: "invalidReport"),
        .init(name: "help", takes: .nothing, summary: "Show the options of the command", short: "h")
    ]

    package static let exitStatuses: [(status: Int, meaning: String)] = [
        (0, "Completed success"),
        (1, "Completed invalidity, differing documents with diff --check, provider incompatibility or query false/null with --exit-status"),
        (2, "Usage or configuration error, or an unavailable capability"),
        (3, "Query compilation failure"),
        (4, "Empty query with --exit-status, or an allowed absent Pointer"),
        (5, "Strict JSON, query, Patch or schema failure"),
        (6, "Resource limit reached"),
        (7, "Input or output failure"),
        (130, "Cancelled")
    ]

    package static var features: [String] { commands.flatMap(\.features) + ["jsonc", "i-json"] }

    private static let input = CLIOperand(name: "INPUT", kind: .path)
    private static let inputs = CLIOperand(name: "INPUT", kind: .path, repeats: true)
    private static let numberStyles = CLIOption.Takes.value(.choice(["preserved", "normalized"]))
    private static let framings = CLIOption.Takes.value(.choice(["document", "values", "ndjson"]))
    private static let jsonc = CLIOption(name: "jsonc", takes: .nothing, summary: "Accept comments and trailing commas in JSON input")
    private static let iJSON = CLIOption(name: "i-json", takes: .nothing, summary: "Refuse input outside RFC 7493 (I-JSON)")
    private static let resource = CLIOption(name: "resource", takes: .value(.resource), summary: "Offline schema resource", repeats: true)
    private static let compact = CLIOption(name: "compact", takes: .nothing, summary: "Write one line without whitespace", short: "c", alias: "compact-output")
    private static let indent = CLIOption(name: "indent", takes: .value(.integer(0...8)), summary: "Indent with this many spaces", standard: "2", invalidValue: "invalidIndentation")
    private static let tab = CLIOption(name: "tab", takes: .nothing, summary: "Indent with tabs")
    private static let sortKeys = CLIOption(name: "sort-keys", takes: .nothing, summary: "Sort object keys by Unicode scalars", short: "S")

    package static let commands: [CLICommand] = [
        CLICommand(name: "format", summary: "Format one strict JSON document.", features: ["format"],
                   forms: [.init(operands: [input])],
                   options: [compact, indent, tab, sortKeys,
                             .init(name: "number-style", takes: numberStyles, summary: "Spelling of written numbers", standard: "preserved", invalidValue: "invalidNumberStyle"),
                             iJSON, jsonc]),
        CLICommand(name: "validate", summary: "Validate strict JSON with an optional offline schema.", features: ["validate"],
                   forms: [.init(operands: [input])],
                   options: [.init(name: "schema", takes: .value(.path), summary: "Draft 2020-12 schema to validate against"), resource,
                             .init(name: "max-issues", takes: .value(.count), summary: "Collect up to this many issues"), iJSON, jsonc]),
        CLICommand(name: "pointer", summary: "Select an RFC 6901 Pointer; null differs from absence.", features: ["pointer"],
                   forms: [.init(operands: [.init(name: "POINTER", kind: .text("POINTER"), required: true), input])],
                   options: [.init(name: "allow-missing", takes: .nothing, summary: "Exit 4 without output when nothing is selected"), jsonc]),
        CLICommand(name: "patch", summary: "Apply a staged JSON Patch or merge patch from --patch PATH.", features: ["patch"],
                   forms: [.init(operands: [input])],
                   options: [.init(name: "patch", takes: .value(.path), summary: "The patch to apply (required)"),
                             .init(name: "merge", takes: .nothing, summary: "Read the patch as an RFC 7396 merge patch"), jsonc]),
        CLICommand(name: "diff", summary: "Write the patch that turns one document into another.", features: ["diff"],
                   forms: [.init(operands: [.init(name: "BEFORE", kind: .path, required: true), .init(name: "AFTER", kind: .path, required: true)])],
                   options: [.init(name: "match-key", takes: .value(.text("KEY")), summary: "Match array records by this member"),
                             .init(name: "merge", takes: .nothing, summary: "Write an RFC 7396 merge patch"),
                             .init(name: "check", takes: .nothing, summary: "Exit 1 when the documents differ"), jsonc]),
        CLICommand(name: "inspect", summary: "Report the observed shape of an array, or the node structure.", features: ["inspect-shape", "inspect-structure"],
                   forms: [.init(words: ["shape"], operands: [input]), .init(words: ["structure"], operands: [input])],
                   options: [.init(name: "at", takes: .value(.text("POINTER")), summary: "Array or subtree to inspect"),
                             .init(name: "max-rows", takes: .value(.count), summary: "Examine only the first rows", forms: ["shape"]),
                             .init(name: "max-depth", takes: .value(.count), summary: "Do not descend below this depth", forms: ["structure"]),
                             .init(name: "max-nodes", takes: .value(.count), summary: "Stop after this many nodes", forms: ["structure"]), jsonc]),
        CLICommand(name: "query", summary: "Pull exact filter results with complete input validation.", features: ["query"],
                   forms: [.init(operands: [.init(name: "FILTER", kind: .text("FILTER"), required: true), inputs])],
                   options: [.init(name: "filter-file", takes: .value(.path), summary: "Read the filter from a file; replaces FILTER", short: "f"),
                             .init(name: "input-framing", takes: framings, summary: "How input values are separated", standard: "values", invalidValue: "invalidInputFraming"),
                             .init(name: "null-input", takes: .nothing, summary: "Run once with null as input", short: "n"),
                             .init(name: "slurp", takes: .nothing, summary: "Collect all inputs into one array", short: "s"),
                             .init(name: "raw-input", takes: .nothing, summary: "Read text lines instead of JSON", short: "R"),
                             .init(name: "arg", takes: .binding(.text("TEXT")), summary: "Bind a variable to text", repeats: true),
                             .init(name: "argjson", takes: .binding(.text("JSON")), summary: "Bind a variable to a JSON value", repeats: true),
                             .init(name: "rawfile", takes: .binding(.path), summary: "Bind a variable to the text of a file", repeats: true),
                             .init(name: "slurpfile", takes: .binding(.path), summary: "Bind a variable to the JSON values of a file", repeats: true),
                             .init(name: "args", takes: .remainingArguments, summary: "Pass the remaining arguments as text"),
                             .init(name: "jsonargs", takes: .remainingArguments, summary: "Pass the remaining arguments as JSON"),
                             compact, indent, tab, sortKeys,
                             .init(name: "number-style", takes: numberStyles, summary: "Spelling of written numbers", standard: "preserved", invalidValue: "invalidNumberStyle"),
                             .init(name: "ascii-output", takes: .nothing, summary: "Escape non-ASCII characters", short: "a"),
                             .init(name: "raw-output", takes: .nothing, summary: "Write strings without quotes", short: "r"),
                             .init(name: "raw-output0", takes: .nothing, summary: "Like --raw-output, separated by NUL"),
                             .init(name: "join-output", takes: .nothing, summary: "Like --raw-output, without separators", short: "j"),
                             .init(name: "exit-status", takes: .nothing, summary: "Exit status from the last result", short: "e"),
                             .init(name: "unbuffered", takes: .nothing, summary: "Hand over each record as it completes"),
                             .init(name: "division-scale", takes: .value(.count), summary: "Digits of a repeating division; needs --rounding"),
                             .init(name: "rounding", takes: .value(.choice(["half-even"])), summary: "Rounding of a repeating division", invalidValue: "invalidDivisionPolicy"), jsonc],
                   usage: "FILTER"),
        CLICommand(name: "jsonpath", summary: "Select ordered RFC 9535 occurrences from one strict document.", features: ["jsonpath"],
                   forms: [.init(operands: [.init(name: "QUERY", kind: .text("QUERY"), required: true), input])],
                   options: [.init(name: "number-style", takes: numberStyles, summary: "Spelling of written numbers", standard: "normalized", invalidValue: "invalidNumberStyle"), jsonc],
                   usage: "QUERY"),
        CLICommand(name: "stream", summary: "Check, copy records, or pull root-array elements.", features: ["stream"],
                   forms: [.init(words: ["check"], operands: [inputs]), .init(words: ["cat"], operands: [inputs]), .init(words: ["array"], operands: [inputs])],
                   options: [.init(name: "framing", takes: framings, summary: "How records are separated", standard: "values", forms: ["check", "cat"], invalidValue: "invalidInputFraming"),
                             .init(name: "number-style", takes: numberStyles, summary: "Spelling of written numbers", standard: "normalized", forms: ["cat", "array"], invalidValue: "invalidNumberStyle"),
                             iJSON, jsonc]),
        CLICommand(name: "schema", summary: "Compile an offline Draft 2020-12 schema, infer one from data, or write an example.", features: ["schema-check", "openai-format", "openai-tool", "anthropic-format", "anthropic-tool", "gemini-format", "mcp-tool", "schema-infer", "schema-example"],
                   forms: [.init(words: ["check"], operands: [schema]), .init(words: ["provider", "openai-format"], operands: [schema]),
                           .init(words: ["provider", "openai-tool"], operands: [schema]), .init(words: ["provider", "anthropic-format"], operands: [schema]),
                           .init(words: ["provider", "anthropic-tool"], operands: [schema]), .init(words: ["provider", "gemini-format"], operands: [schema]),
                           .init(words: ["provider", "mcp-tool"], operands: [schema]), .init(words: ["infer"], operands: [inputs]),
                           .init(words: ["example"], operands: [.init(name: "SCHEMA", kind: .path)])],
                   options: [.init(name: "resource", takes: .value(.resource), summary: "Offline schema resource", repeats: true, forms: ["check", "provider", "example"]),
                             .init(name: "name", takes: .value(.text("NAME")), summary: "Name of the format or tool (required, except for anthropic-format and gemini-format)", forms: ["provider"]),
                             .init(name: "description", takes: .value(.text("TEXT")), summary: "Description of the format or tool", forms: ["provider"]),
                             .init(name: "framing", takes: framings, summary: "How records are separated", standard: "values", forms: ["infer"], invalidValue: "invalidInputFraming"),
                             .init(name: "strict", takes: .nothing, summary: "Allow no members other than the ones seen", forms: ["infer"]),
                             .init(name: "enum-limit", takes: .value(.count), summary: "List up to this many repeated strings as enum", standard: "0", forms: ["infer"]),
                             .init(name: "formats", takes: .nothing, summary: "Detect date-time, date, uuid, uri and email", forms: ["infer"]),
                             .init(name: "bounds", takes: .nothing, summary: "Write the smallest and largest numbers seen", forms: ["infer"]),
                             .init(name: "examples", takes: .value(.count), summary: "List up to this many different values as examples", standard: "0", forms: ["infer"]),
                             .init(name: "tuples", takes: .value(.count), summary: "Describe arrays of one length up to this by position", standard: "0", forms: ["infer"]),
                             .init(name: "seed", takes: .value(.count), summary: "Vary the example; the same seed gives the same value", forms: ["example"]),
                             .init(name: "assert-formats", takes: .nothing, summary: "Check known formats such as email, too", forms: ["example"]),
                             .init(name: "max-attempts", takes: .value(.count), summary: "Give up after validating this many candidates", standard: "16", forms: ["example"]),
                             .init(name: "provenance", takes: .nothing, summary: "Write the value with its verdict, seed and digests", forms: ["example"]),
                             .init(name: "compact", takes: .nothing, summary: "Write one line without whitespace", short: "c", alias: "compact-output", forms: ["infer", "example"]),
                             .init(name: "indent", takes: .value(.integer(0...8)), summary: "Indent with this many spaces", standard: "2", forms: ["infer", "example"], invalidValue: "invalidIndentation"),
                             .init(name: "tab", takes: .nothing, summary: "Indent with tabs", forms: ["infer", "example"]), jsonc],
                   usage: "check"),
        CLICommand(name: "types", summary: "Write Swift Codable types for data or a schema.", features: ["types-swift"],
                   forms: [.init(operands: [inputs])],
                   options: [.init(name: "from-schema", takes: .nothing, summary: "Read the input as a JSON Schema instead of data"),
                             .init(name: "root-name", takes: .value(.text("NAME")), summary: "Name of the type for the whole document", standard: "Root"),
                             .init(name: "public", takes: .nothing, summary: "Write public types with initializers"),
                             .init(name: "numbers", takes: .value(.choice(["decimal", "double", "json-number"])), summary: "Swift type of numbers with a fraction", standard: "decimal", invalidValue: "invalidNumberType"),
                             .init(name: "framing", takes: framings, summary: "How data records are separated", standard: "values", invalidValue: "invalidInputFraming"),
                             .init(name: "enum-limit", takes: .value(.count), summary: "Turn up to this many repeated strings into an enum", standard: "0"),
                             .init(name: "formats", takes: .nothing, summary: "Use Date, UUID and URL where all strings in the data allow it"), jsonc]),
        CLICommand(name: "cbor", summary: "Convert between JSON and CBOR (RFC 8949).", features: ["cbor-encode", "cbor-decode"],
                   forms: [.init(words: ["encode"], operands: [input]), .init(words: ["decode"], operands: [input])],
                   options: [.init(name: "deterministic", takes: .nothing, summary: "Write the deterministic encoding, or refuse any other when decoding"),
                             .init(name: "numbers", takes: .value(.choice(["exact", "refusing", "rounded"])), summary: "Numbers that need a tag to stay exact", standard: "exact", forms: ["encode"], invalidValue: "invalidNumberPolicy"),
                             .init(name: "substitute", takes: .nothing, summary: "Replace what JSON cannot hold instead of failing", forms: ["decode"]),
                             .init(name: "notation", takes: .nothing, summary: "Write RFC 8949 diagnostic notation instead of JSON", forms: ["decode"]),
                             .init(name: "compact", takes: .nothing, summary: "Write one line without whitespace", short: "c", alias: "compact-output", forms: ["decode"]),
                             .init(name: "indent", takes: .value(.integer(0...8)), summary: "Indent with this many spaces", standard: "2", forms: ["decode"], invalidValue: "invalidIndentation"),
                             .init(name: "tab", takes: .nothing, summary: "Indent with tabs", forms: ["decode"]),
                             .init(name: "sort-keys", takes: .nothing, summary: "Sort object keys by Unicode scalars", short: "S", forms: ["decode"]),
                             .init(name: "jsonc", takes: .nothing, summary: "Accept comments and trailing commas in JSON input", forms: ["encode"])],
                   usage: "encode"),
        CLICommand(name: "render", summary: "Produce static/interactive HTML, text or Markdown.", features: ["render-html", "render-markdown", "render-text"],
                   forms: [.init(operands: [input])],
                   options: [.init(name: "format", takes: .value(.choice(["html", "markdown", "text"])), summary: "Output format", standard: "html", invalidValue: "capabilityUnavailable"),
                             .init(name: "html", takes: .value(.path), summary: "Shorthand for HTML --output PATH"),
                             .init(name: "presentation", takes: .value(.choice(["static", "interactive"])), summary: "HTML without or with scripts", standard: "static", invalidValue: "invalidPresentation"),
                             .init(name: "theme", takes: .value(.choice(["system", "light", "dark"])), summary: "HTML color scheme", standard: "system", invalidValue: "invalidTheme"),
                             .init(name: "title", takes: .value(.text("TEXT")), summary: "HTML page title"),
                             .init(name: "layout", takes: .value(.choice(["structured", "syntax"])), summary: "HTML layout", standard: "structured", invalidValue: "invalidLayout"),
                             .init(name: "string-preview", takes: .value(.count), summary: "Shorten HTML strings after this many scalars"),
                             .init(name: "full-values", takes: .nothing, summary: "Show complete values in HTML"),
                             .init(name: "inline-formatting", takes: .value(.choice(["off", "declared", "automatic"])), summary: "Formatting inside HTML strings", standard: "automatic", invalidValue: "invalidInlineFormatting"),
                             .init(name: "value-previews", takes: .value(.choice(["off", "standard"])), summary: "Color and image previews in HTML", standard: "standard", invalidValue: "invalidValuePreviews"), jsonc]),
        CLICommand(name: "capabilities", summary: "Describe the commands and options of this build; reads no input.", features: ["capabilities"],
                   forms: [.init(operands: [])],
                   options: [.init(name: "json", takes: .nothing, summary: "Write the complete version 1 description as JSON")]),
        CLICommand(name: "completions", summary: "Write the completion script for bash, zsh or fish.", features: ["completions"],
                   forms: [.init(operands: [.init(name: "SHELL", kind: .choice(["bash", "zsh", "fish"]), required: true)])],
                   options: [])
    ]
    private static let schema = CLIOperand(name: "SCHEMA", kind: .path, required: true)
}
