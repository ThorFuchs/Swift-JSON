// SPDX-License-Identifier: Apache-2.0
import JSON
import JSONCLIEngine
import JSONFilterRuntime

/// One `swift-json` command, runnable in-process.
///
/// A command is its CLI spelling (``arguments``, without the program name) plus
/// the named files it refers to (``files``: a schema, a patch, schema
/// resources). Build one with the typed factories, such as
/// ``jsonPath(_:numberStyle:)`` or ``validate(schema:resources:maxIssues:)``, or from the
/// CLI spelling with ``parse(arguments:files:)``. ``run(on:limits:)-([UInt8],_)`` returns
/// exactly the bytes, diagnostics and exit status the `swift-json` executable
/// produces for the same arguments, because both run the same engine.
///
/// ```swift
/// let result = try await JSONCommand.jsonPath("$.store.book[*].author")
///     .run(on: bytes)
///     .get()
/// print(result.outputText)
/// ```
public struct JSONCommand: Sendable, Hashable {
    /// The CLI arguments after `swift-json`, for example `["pointer", "/a/0"]`.
    /// The input document is standard input (`-`) unless the arguments name
    /// one of ``files``.
    public var arguments: [String]
    /// Named inputs the arguments refer to, such as `schema.json` for
    /// `validate --schema schema.json`. Nothing is read from the file system.
    public var files: [String: [UInt8]]

    /// Creates a command from its CLI spelling without checking it.
    /// ``run(on:limits:)-([UInt8],_)`` reports a usage failure for invalid arguments.
    /// - Parameters:
    ///   - arguments: The arguments after `swift-json`.
    ///   - files: Named inputs the arguments refer to.
    public init(arguments: [String], files: [String: [UInt8]] = [:]) {
        self.arguments = arguments; self.files = files
    }

    /// Checks a CLI spelling with the executable's argument grammar.
    /// - Parameters:
    ///   - arguments: The arguments after `swift-json`.
    ///   - files: Named inputs the arguments refer to.
    /// - Throws: ``JSONCommandFailure`` with category `usage` for an unknown
    ///   command or option, a missing value or conflicting options.
    public static func parse(arguments: [String], files: [String: [UInt8]] = [:]) throws(JSONCommandFailure) -> JSONCommand {
        do {
            var context = try CLIJobContext(limits: .init(profile: .balanced))
            _ = try CLIArguments(arguments, context: &context)
        } catch {
            throw JSONCommandFailure(CLIDiagnostics.classify(error))
        }
        return JSONCommand(arguments: arguments, files: files)
    }

    /// The command name, such as `jsonpath` or `validate`.
    public var name: String? { arguments.first }

    /// The command as a POSIX shell line a person can paste into a terminal.
    ///
    /// When `file` is given it replaces the standard-input placeholder `-`, or
    /// is appended as the input path. Arguments are single-quoted when needed.
    /// Files in ``files`` appear by name; the person must have them on disk.
    /// - Parameter file: The input path to show, or `nil` to read standard input.
    public func shellCommand(file: String? = nil) -> String {
        var words = arguments
        if let file {
            if let index = words.lastIndex(of: "-") { words[index] = file } else { words.append(file) }
        }
        return (["swift-json"] + words).map(Self.shellQuoted).joined(separator: " ")
    }

    static func shellQuoted(_ word: String) -> String {
        let safe = !word.isEmpty && word.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", "-", "_", ".", "/", ":", "=", "@", "%", "+", ",": true
            default: false
            }
        }
        if safe { return word }
        return "'" + word.replacing("'", with: "'\\''") + "'"
    }
}

// MARK: - Typed factories

extension JSONCommand {
    /// How written JSON is laid out.
    public enum Layout: Sendable, Hashable {
        /// One line, no insignificant whitespace (`--compact`).
        case compact
        /// Indented with the given number of spaces, 0 through 8 (`--indent`).
        case spaces(Int)
        /// Indented with tabs (`--tab`).
        case tabs
        /// Two-space indentation, the CLI default.
        public static let standard = Layout.spaces(2)
        var arguments: [String] {
            switch self {
            case .compact: ["--compact"]
            case .spaces(2): []
            case .spaces(let count): ["--indent", String(count)]
            case .tabs: ["--tab"]
            }
        }
    }
    /// How numbers are spelled in written JSON.
    public enum NumberStyle: String, Sendable, Hashable {
        /// The exact source spelling.
        case preserved
        /// The canonical plain-decimal spelling.
        case normalized
        /// `jsonpath` and `stream` default to `normalized`, unlike `format`.
        var recordArguments: [String] { self == .normalized ? [] : ["--number-style", rawValue] }
    }
    /// How a stream of records is framed.
    public enum Framing: String, Sendable, Hashable {
        /// Whitespace-separated JSON values.
        case values
        /// Exactly one JSON document.
        case document
        /// Newline-delimited JSON, one value per line.
        case ndjson
    }

    /// `format`: rewrites the document with the given layout.
    /// - Parameters:
    ///   - layout: Indentation of the written JSON.
    ///   - sortKeys: Sort object keys by Unicode scalars (`--sort-keys`).
    ///   - numberStyle: Spelling of written numbers (`--number-style`).
    public static func format(_ layout: Layout = .standard, sortKeys: Bool = false, numberStyle: NumberStyle = .preserved) -> JSONCommand {
        var arguments = ["format"] + layout.arguments
        if sortKeys { arguments.append("--sort-keys") }
        if numberStyle != .preserved { arguments += ["--number-style", numberStyle.rawValue] }
        return JSONCommand(arguments: arguments)
    }

    /// `pointer`: selects the value at an RFC 6901 JSON Pointer.
    /// - Parameter allowMissing: Exit with status 4 and no output, instead of
    ///   failing, when the pointer selects nothing.
    /// - Parameter pointer: The pointer, such as `/store/book/0`.
    public static func pointer(_ pointer: String, allowMissing: Bool = false) -> JSONCommand {
        JSONCommand(arguments: ["pointer"] + (allowMissing ? ["--allow-missing"] : []) + ["--", pointer])
    }

    /// `jsonpath`: evaluates an RFC 9535 JSONPath query. Each match is one
    /// compact line `{"path":…,"value":…}` with its normalized path.
    /// - Parameters:
    ///   - query: The JSONPath query, such as `$.store.book[*]`.
    ///   - numberStyle: Spelling of written numbers (`--number-style`).
    public static func jsonPath(_ query: String, numberStyle: NumberStyle = .normalized) -> JSONCommand {
        JSONCommand(arguments: ["jsonpath"] + numberStyle.recordArguments + ["--", query])
    }

    /// Options of the `query` command, named after their CLI flags.
    public struct QueryOptions: Sendable, Hashable {
        /// Layout of written values.
        public var layout: Layout = .standard
        /// Sort object keys (`--sort-keys`).
        public var sortKeys = false
        /// Write strings without quotes (`--raw-output`).
        public var rawOutput = false
        /// Write strings without quotes or newlines (`--join-output`).
        public var joinOutput = false
        /// Escape non-ASCII characters (`--ascii-output`).
        public var asciiOutput = false
        /// Run the filter once with `null` as input (`--null-input`).
        public var nullInput = false
        /// Collect all input values into one array (`--slurp`).
        public var slurp = false
        /// Read raw text lines instead of JSON (`--raw-input`).
        public var rawInput = false
        /// Framing of the input values (`--input-framing`).
        public var inputFraming: Framing?
        /// Exit status from the last output's truthiness (`--exit-status`).
        public var exitStatus = false
        /// String variables (`--arg name value`), bound as `$name`.
        public var variables: [String: String] = [:]
        /// JSON variables (`--argjson name text`), bound as `$name`.
        public var jsonVariables: [String: String] = [:]
        /// Creates default options.
        public init() {}
        var arguments: [String] {
            var arguments = layout.arguments
            let flags: [(Bool, String)] = [(sortKeys, "--sort-keys"), (rawOutput, "--raw-output"), (joinOutput, "--join-output"),
                                           (asciiOutput, "--ascii-output"), (nullInput, "--null-input"), (slurp, "--slurp"),
                                           (rawInput, "--raw-input"), (exitStatus, "--exit-status")]
            arguments += flags.filter(\.0).map(\.1)
            if let inputFraming { arguments += ["--input-framing", inputFraming.rawValue] }
            for (name, value) in variables.sorted(by: { $0.key < $1.key }) { arguments += ["--arg", name, value] }
            for (name, value) in jsonVariables.sorted(by: { $0.key < $1.key }) { arguments += ["--argjson", name, value] }
            return arguments
        }
    }

    /// `query`: runs a filter in the jq-compatible transform language.
    /// - Parameters:
    ///   - filter: The filter program, such as `.items[] | .name`.
    ///   - options: Output, input and variable options.
    public static func query(_ filter: String, options: QueryOptions = .init()) -> JSONCommand {
        JSONCommand(arguments: ["query"] + options.arguments + ["--", filter])
    }

    /// `patch`: applies an RFC 6902 JSON Patch and writes the result.
    /// - Parameter patch: The patch document's bytes.
    public static func patch(_ patch: [UInt8]) -> JSONCommand {
        JSONCommand(arguments: ["patch", "--patch", "patch.json"], files: ["patch.json": patch])
    }

    /// `patch --merge`: applies an RFC 7396 merge patch and writes the result.
    /// - Parameter patch: The merge patch document's bytes.
    public static func mergePatch(_ patch: [UInt8]) -> JSONCommand {
        JSONCommand(arguments: ["patch", "--merge", "--patch", "patch.json"], files: ["patch.json": patch])
    }

    /// The patch format the `diff` command writes.
    public enum DiffFormat: Sendable, Hashable {
        /// An RFC 6902 JSON Patch. With `matchKey`, array records are matched by that
        /// member (`--match-key`), so reordered records become `move` operations.
        case patch(matchKey: String? = nil)
        /// An RFC 7396 merge patch (`--merge`).
        case mergePatch
    }

    /// `diff`: writes the patch that turns the document into `after`. Equal
    /// documents give an empty patch.
    /// - Parameters:
    ///   - after: The changed document's bytes.
    ///   - format: The patch format and its options.
    ///   - check: Exit with status 1 when the documents differ (`--check`); the patch is
    ///     written either way. Otherwise the exit status is 0 for any two documents.
    public static func diff(to after: [UInt8], as format: DiffFormat = .patch(), check: Bool = false) -> JSONCommand {
        var arguments = ["diff"]
        switch format {
        case .patch(let matchKey): if let matchKey { arguments.append("--match-key=" + matchKey) }
        case .mergePatch: arguments.append("--merge")
        }
        if check { arguments.append("--check") }
        return JSONCommand(arguments: arguments + ["--", "-", "after.json"], files: ["after.json": after])
    }

    /// `inspect shape`: reports which kinds and members the rows of one array have,
    /// with counts and the examined share of the rows. The counts describe this
    /// document; they are not a schema.
    /// - Parameters:
    ///   - pointer: The RFC 6901 JSON Pointer of the array; the document itself when empty.
    ///   - maxRows: Examine only this many rows from the start (`--max-rows`).
    public static func inspectShape(at pointer: String = "", maxRows: Int? = nil) -> JSONCommand {
        JSONCommand(arguments: ["inspect"] + (pointer.isEmpty ? [] : ["--at=" + pointer]) + (maxRows.map { ["--max-rows", String($0)] } ?? []) + ["shape"])
    }

    /// `inspect structure`: lists the document's nodes in order with JSON Pointer,
    /// kind, depth and child count, without their values.
    /// - Parameters:
    ///   - pointer: The RFC 6901 JSON Pointer of the subtree; the document itself when empty.
    ///   - maxDepth: Do not descend below this depth (`--max-depth`); the selected node has depth 0.
    ///   - maxNodes: Stop after this many nodes (`--max-nodes`).
    public static func inspectStructure(at pointer: String = "", maxDepth: Int? = nil, maxNodes: Int? = nil) -> JSONCommand {
        JSONCommand(arguments: ["inspect"] + (pointer.isEmpty ? [] : ["--at=" + pointer]) + (maxDepth.map { ["--max-depth", String($0)] } ?? [])
            + (maxNodes.map { ["--max-nodes", String($0)] } ?? []) + ["structure"])
    }

    /// `validate`: validates the document against a JSON Schema 2020-12 and
    /// writes `{"valid":…,"issues":[…],"truncated":…}`; exit status 1 when invalid.
    /// - Parameters:
    ///   - schema: The schema document's bytes.
    ///   - resources: Offline schema resources by retrieval URI.
    ///   - maxIssues: Collect up to this many issues instead of stopping at the first.
    public static func validate(schema: [UInt8], resources: [String: [UInt8]] = [:], maxIssues: Int? = nil) -> JSONCommand {
        var command = JSONCommand(arguments: ["validate", "--schema", "schema.json"], files: ["schema.json": schema])
        command.addResources(resources)
        if let maxIssues { command.arguments += ["--max-issues", String(maxIssues)] }
        return command
    }

    /// `schema check`: compiles the input document as a JSON Schema and writes
    /// compilation metadata.
    /// - Parameter resources: Offline schema resources by retrieval URI.
    public static func schemaCheck(resources: [String: [UInt8]] = [:]) -> JSONCommand {
        var command = JSONCommand(arguments: ["schema", "check", "-"])
        command.addResources(resources)
        return command
    }

    /// Options of `schema infer`, named after their CLI flags. `enumLimit`, `bounds` and
    /// `examples` copy values from the data into the schema.
    public struct InferenceOptions: Sendable, Hashable {
        /// Layout of the written schema.
        public var layout: Layout = .standard
        /// How records are separated (`--framing`); `values` when `nil`.
        public var framing: Framing?
        /// Allow no members other than the ones seen (`--strict`).
        public var strict = false
        /// List up to this many repeated strings as `enum` (`--enum-limit`).
        public var enumLimit = 0
        /// Detect `date-time`, `date`, `uuid`, `uri` and `email` (`--formats`).
        public var formats = false
        /// Write the smallest and largest numbers seen (`--bounds`).
        public var bounds = false
        /// List up to this many different values as `examples` (`--examples`).
        public var examples = 0
        /// Describe arrays that all have one length, up to this, by position (`--tuples`).
        public var tuples = 0
        /// Creates default options.
        public init() {}
        var arguments: [String] {
            var arguments = layout.arguments
            if let framing { arguments += ["--framing", framing.rawValue] }
            for (flag, name) in [(strict, "--strict"), (formats, "--formats"), (bounds, "--bounds")] where flag { arguments.append(name) }
            // `=` keeps a negative number an option value, which the command then refuses.
            for (count, name) in [(enumLimit, "--enum-limit"), (examples, "--examples"), (tuples, "--tuples")] where count != 0 { arguments.append("\(name)=\(count)") }
            return arguments
        }
    }

    /// `schema infer`: writes a JSON Schema 2020-12 that every record of the input
    /// satisfies. It describes the data, not the intent behind it.
    /// - Parameter options: Layout, framing and what to state beyond kinds and members.
    public static func inferSchema(options: InferenceOptions = .init()) -> JSONCommand {
        JSONCommand(arguments: ["schema", "infer"] + options.arguments)
    }

    /// `schema example`: writes a value for the schema in the input. The value is written
    /// only after the validator accepted it. Without one, ``JSONCommandFailure`` says
    /// whether the schema accepts nothing, needs an unsupported construction, or no
    /// candidate fitted within the attempts.
    /// - Parameters:
    ///   - seed: Varies the value (`--seed`); the smallest candidate when `nil`.
    ///   - resources: Offline schema resources by retrieval URI.
    ///   - assertsFormats: Check known formats such as `email`, too (`--assert-formats`).
    ///   - provenance: Write the verdict, seed and digests with the value (`--provenance`).
    ///   - layout: Layout of the written value.
    public static func schemaExample(seed: UInt64? = nil, resources: [String: [UInt8]] = [:], assertsFormats: Bool = false,
                                     provenance: Bool = false, layout: Layout = .standard) -> JSONCommand {
        var command = JSONCommand(arguments: ["schema", "example"] + layout.arguments + (seed.map { ["--seed", String($0)] } ?? [])
            + (assertsFormats ? ["--assert-formats"] : []) + (provenance ? ["--provenance"] : []))
        command.addResources(resources)
        return command
    }

    /// Options of `types`, named after their CLI flags.
    public struct TypesOptions: Sendable, Hashable {
        /// The Swift type of numbers with a fraction.
        public enum Numbers: String, Sendable, Hashable {
            /// Foundation's `Decimal`.
            case decimal
            /// `Double`, which rounds.
            case double
            /// Swift-JSON's `JSONNumber`.
            case jsonNumber = "json-number"
        }
        /// Name of the type for the whole document (`--root-name`).
        public var rootName = "Root"
        /// Write public types with initializers (`--public`).
        public var isPublic = false
        /// The Swift type of numbers with a fraction (`--numbers`).
        public var numbers: Numbers = .decimal
        /// Creates default options.
        public init() {}
        var arguments: [String] {
            (rootName == "Root" ? [] : ["--root-name=" + rootName]) + (isPublic ? ["--public"] : []) + (numbers == .decimal ? [] : ["--numbers", numbers.rawValue])
        }
    }

    /// `types`: writes Swift `Codable` types that decode every record of the input.
    /// - Parameters:
    ///   - framing: How records are separated (`--framing`); `values` when `nil`.
    ///   - enumLimit: Turn up to this many repeated strings into an enum (`--enum-limit`).
    ///   - formats: Use `Date`, `UUID` and `URL` where all strings allow it (`--formats`).
    ///   - options: Names, access and number type of the generated source.
    public static func types(framing: Framing? = nil, enumLimit: Int = 0, formats: Bool = false, options: TypesOptions = .init()) -> JSONCommand {
        JSONCommand(arguments: ["types"] + options.arguments + (framing.map { ["--framing", $0.rawValue] } ?? [])
            + (enumLimit == 0 ? [] : ["--enum-limit=\(enumLimit)"]) + (formats ? ["--formats"] : []))
    }

    /// `types --from-schema`: writes Swift `Codable` types for the input, a JSON Schema.
    /// - Parameter options: Names, access and number type of the generated source.
    public static func typesFromSchema(options: TypesOptions = .init()) -> JSONCommand {
        JSONCommand(arguments: ["types", "--from-schema"] + options.arguments)
    }

    /// What `cbor encode` does with a number that neither a CBOR integer nor a
    /// floating-point value holds (`--numbers`).
    public enum CBORNumbers: String, Sendable, Hashable {
        /// Keep it exact with the tags for big integers and decimal fractions.
        case exact
        /// Fail.
        case refusing
        /// Take the nearest floating-point value.
        case rounded
    }

    /// `cbor encode`: writes the input, one JSON document, as CBOR bytes.
    /// - Parameters:
    ///   - deterministic: Write the shortest form with sorted keys (`--deterministic`).
    ///   - numbers: Numbers that need a tag to stay exact (`--numbers`).
    public static func cborEncode(deterministic: Bool = false, numbers: CBORNumbers = .exact) -> JSONCommand {
        JSONCommand(arguments: ["cbor", "encode"] + (deterministic ? ["--deterministic"] : []) + (numbers == .exact ? [] : ["--numbers", numbers.rawValue]))
    }

    /// `cbor decode`: writes the input, one CBOR data item, as JSON.
    /// - Parameters:
    ///   - deterministic: Refuse any encoding but the deterministic one (`--deterministic`).
    ///   - substitutes: Replace what JSON cannot hold, such as bytes by base64url text,
    ///     instead of failing (`--substitute`).
    ///   - layout: Layout of the written document.
    public static func cborDecode(deterministic: Bool = false, substitutes: Bool = false, layout: Layout = .standard) -> JSONCommand {
        JSONCommand(arguments: ["cbor", "decode"] + layout.arguments + (deterministic ? ["--deterministic"] : []) + (substitutes ? ["--substitute"] : []))
    }

    /// `cbor decode --notation`: writes the diagnostic notation of the input, one CBOR
    /// data item, which shows bytes, tags and keys of any kind.
    public static func cborNotation() -> JSONCommand { JSONCommand(arguments: ["cbor", "decode", "--notation"]) }

    /// The mode of the `stream` command.
    public enum StreamMode: String, Sendable, Hashable {
        /// Check framing and write `{"completed":true,"inputRecords":n}`.
        case check
        /// Write each record compactly on its own line.
        case cat
        /// Stream the elements of one top-level array, one per line.
        case array
    }

    /// `stream`: processes a stream of records.
    /// - Parameters:
    ///   - mode: Check, copy or split the records.
    ///   - framing: How records are separated; `values` when `nil`.
    ///   - numberStyle: Spelling of written numbers (`--number-style`). With
    ///     ``StreamMode/check``, which writes none, `preserved` is a usage failure.
    public static func stream(_ mode: StreamMode, framing: Framing? = nil, numberStyle: NumberStyle = .normalized) -> JSONCommand {
        JSONCommand(arguments: ["stream", mode.rawValue] + (framing.map { ["--framing", $0.rawValue] } ?? []) + numberStyle.recordArguments)
    }

    /// Output of the `render` command.
    public enum RenderFormat: Sendable, Hashable {
        /// A self-contained HTML page.
        case html(theme: Theme = .system, presentation: Presentation = .static, title: String? = nil)
        /// A fenced Markdown `json` block.
        case markdown
        /// Tab-indented plain text.
        case text
    }
    /// Color scheme of rendered HTML (`--theme`).
    public enum Theme: String, Sendable, Hashable {
        /// Follow the reader's light or dark appearance.
        case system
        /// Always light.
        case light
        /// Always dark.
        case dark
    }
    /// Behavior of rendered HTML (`--presentation`).
    public enum Presentation: String, Sendable, Hashable {
        /// A formatted page without scripts.
        case `static`
        /// A page with an outline, search and JSON Pointer actions.
        case interactive
    }

    /// `render`: renders the document as HTML, Markdown or text.
    /// - Parameter format: The output format and its options.
    public static func render(_ format: RenderFormat = .html()) -> JSONCommand {
        switch format {
        case .html(let theme, let presentation, let title):
            var arguments = ["render"]
            if theme != .system { arguments += ["--theme", theme.rawValue] }
            if presentation != .static { arguments += ["--presentation", presentation.rawValue] }
            if let title { arguments += ["--title", title] }
            return JSONCommand(arguments: arguments)
        case .markdown: return JSONCommand(arguments: ["render", "--format", "markdown"])
        case .text: return JSONCommand(arguments: ["render", "--format", "text"])
        }
    }

    /// `capabilities --json`: describes every command, option, accepted value and exit
    /// status of this build as one version 1 JSON object. It reads no input.
    ///
    /// An app can build its command menu or option forms from it, and an agent can
    /// check a spelling before it runs one.
    public static func capabilities() -> JSONCommand { JSONCommand(arguments: ["capabilities", "--json"]) }

    /// The same command, reading its inputs as JSON with comments (`--jsonc`).
    public func allowingComments() -> JSONCommand {
        var command = self
        if let index = command.arguments.firstIndex(of: "--") { command.arguments.insert("--jsonc", at: index) }
        else { command.arguments.append("--jsonc") }
        return command
    }

    /// The same command, refusing input outside RFC 7493 (`--i-json`): numbers that
    /// binary64 changes, and noncharacters.
    ///
    /// `format`, `validate` and `stream` accept it; with other commands it is a usage failure.
    public func requiringIJSON() -> JSONCommand {
        var command = self
        if let index = command.arguments.firstIndex(of: "--") { command.arguments.insert("--i-json", at: index) }
        else { command.arguments.append("--i-json") }
        return command
    }

    private mutating func addResources(_ resources: [String: [UInt8]]) {
        for (index, resource) in resources.sorted(by: { $0.key < $1.key }).enumerated() {
            let name = "resource-\(index + 1).json"
            arguments += ["--resource", resource.key + "=" + name]
            files[name] = resource.value
        }
    }
}
