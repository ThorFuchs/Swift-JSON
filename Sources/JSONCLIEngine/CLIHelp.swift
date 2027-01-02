// SPDX-License-Identifier: Apache-2.0
import JSONFilterRuntime

/// Help describes this compiled dialect, rather than a proposed compatibility set.
package enum CLIHelp {
    package static var platform: String {
        #if os(macOS)
        "macOS"
        #elseif os(Linux)
        "Linux-glibc"
        #else
        "unqualified"
        #endif
    }
    package static var architecture: String {
        #if arch(arm64)
        "arm64"
        #elseif arch(x86_64)
        "x86_64"
        #elseif arch(wasm32)
        "wasm32"
        #else
        "unknown"
        #endif
    }
    package static let dialect = "swift-json-filter/1"
    package static var versionJSON: String {
        "{\"version\":\"\(CLIReleaseVersion.value)\",\"revision\":\"\(CLIBuildIdentity.revision)\",\"revisionKind\":\"\(CLIBuildIdentity.kind)\",\"platform\":\"\(platform)\",\"architecture\":\"\(architecture)\",\"features\":[\(CLICommandTable.features.map { "\"\($0)\"" }.joined(separator: ","))],\"dialect\":\"\(dialect)\"}\n"
    }
    package static func text(for command: String?) throws -> String {
        let common = """
        INPUT defaults to stdin (-). JSON is strict UTF-8; duplicate decoded keys fail.
        --limits conservative|balanced|offline    finite resource profile
        --limits-file PATH                       version 1 finite overrides
        --output PATH [--overwrite]              atomic installation after EOF
        --diagnostics human|json --report none|json   stderr only
        --jsonc    accept // and /* */ comments and trailing commas in JSON input
                   (not NDJSON); output stays strict JSON.
        -- terminates option recognition, including leading-dash file names.
        No online references, environment data, shell execution or remote providers.

        """
        let body: String
        switch command {
        case nil:
            body = """
            Usage: swift-json COMMAND [OPTIONS] [INPUT]

            \(commandList)
            help COMMAND    Show command options. --version [--json] shows this build.

            """
        case "format": body = """
            Usage: swift-json format [INPUT] [OPTIONS]
            --compact | --indent 0...8 | --tab  (default two spaces)
            --sort-keys --number-style preserved|normalized (default preserved)
            --i-json refuses input outside RFC 7493: numbers that binary64 changes,
            and noncharacters. The document itself is never altered.
            Emits one complete document followed by LF.

            """
        case "validate": body = """
            Usage: swift-json validate [INPUT] [--schema PATH] [OPTIONS]
            --resource URI=PATH (repeatable) --max-issues N
            --i-json also requires the instance to follow RFC 7493 (exits 5 if not).
            Emits {valid,issues,truncated}. Invalid instance exits 1;
            malformed input, invalid schema or missing offline resource exits 5.

            """
        case "pointer": body = """
            Usage: swift-json pointer POINTER [INPUT] [--allow-missing]
            RFC 6901 selection emits explicit null. Missing with --allow-missing
            emits no value and exits 4; malformed Pointer/index remains an error.

            """
        case "patch": body = """
            Usage: swift-json patch [INPUT] --patch PATH [--merge]
            Staged RFC 6902 operations emit only a successful candidate.
            Root removal emits no JSON value; it differs from JSON null.
            --merge applies PATH as an RFC 7396 merge patch instead: null members
            remove, objects merge, and every other value replaces.

            """
        case "diff": body = """
            Usage: swift-json diff BEFORE AFTER [--match-key KEY | --merge] [--check]
            Emits an RFC 6902 patch that turns BEFORE into AFTER; [] when equal.
            Either document may be stdin (-). Differences exit 0 without --check.
            --check exits 1 when the documents differ, 0 when they are equal; the
            patch is written either way. Number spelling and key order do not count.
            --match-key KEY matches array records by a unique string or number
            member such as id, so reordered records become move operations.
            Arrays without such a key on every element compare by position.
            --merge emits an RFC 7396 merge patch instead; {} when equal objects.
            A new null member cannot be expressed there and exits 5.

            """
        case "inspect": body = """
            Usage: swift-json inspect shape|structure [INPUT] [--at POINTER] [OPTIONS]
            shape reports the rows of one array: how many of each kind, and for object
            rows every member name with present, missing, null and kind counts.
            --max-rows N examines the first N rows only.
            structure lists the nodes in document order with Pointer, kind, depth and
            child count, never their values.
            --max-depth N does not descend below depth N; --max-nodes N stops after N.
            --at POINTER selects the array or subtree (default: the whole document).
            Emits one version 1 object. Its coverage says whether everything was
            examined. The counts describe this document; they are not a schema.

            """
        case "stream": body = """
            Usage: swift-json stream check|cat|array [INPUT...] [OPTIONS]
            check/cat: --framing document|values|ndjson (default values)
            check emits {completed,inputRecords} after all EOF boundaries.
            cat/array emit compact JSON+LF per admitted record/element;
            --number-style preserved|normalized (default normalized) spells numbers.
            --i-json requires every record to follow RFC 7493 (exits 5 if not).
            array requires a root array; its closing syntax and EOF certify success.
            Stdout may contain an accepted prefix on a later failure.

            """
        case "schema": body = """
            Usage: swift-json schema check SCHEMA [--resource URI=PATH] [OPTIONS]
            Compiles one offline Draft 2020-12 object/Boolean schema and emits
            completed metadata. This command does not validate an instance or fetch.
            schema provider openai-format|openai-tool|anthropic-tool|mcp-tool SCHEMA --name NAME
            schema provider anthropic-format|gemini-format SCHEMA
            Optional --description TEXT (with --name) and explicit --resource URI=PATH.
            Frozen profiles of the documented rules preserve declarations unchanged.
            Success emits the fragment for the request, or one MCP tool definition. Incompatible
            or unverified schemas emit bounded compatibility issues and exit 1.
            These local helpers make no API requests and do not guarantee service acceptance.
            schema infer [INPUT...] [OPTIONS]
            Writes a schema that every record of the inputs satisfies: kinds, members in
            order of appearance, and required for members present in every object.
            --framing document|values|ndjson (default values). For the elements of one
            array: swift-json stream array FILE | swift-json schema infer
            --strict adds additionalProperties false. --formats detects date-time, date,
            uuid, uri and email. --tuples N describes arrays of one length up to N by
            position. -c/--compact-output | --indent 0...8 | --tab
            These copy data into the schema: --enum-limit N lists up to N strings that
            repeat, --bounds the smallest and largest numbers, --examples N values.
            schema example [SCHEMA] [OPTIONS]
            Writes a value that the validator accepted for the schema. --seed N varies it.
            --assert-formats checks known formats, too. --max-attempts N (default 16).
            --provenance writes the verdict, seed and digests with the value.
            Optional --resource URI=PATH and the layout options of schema infer.
            No value is written when the schema accepts nothing (exit 5, unsatisfiable),
            needs an unsupported construction (exit 5) or no candidate fits (exit 6).

            """
        case "types": body = """
            Usage: swift-json types [INPUT...] [OPTIONS]
            Writes Swift Codable types that decode every record of the inputs.
            --from-schema reads one JSON Schema 2020-12 instead of data.
            --root-name NAME names the type of the whole document (default Root).
            --public writes public types with initializers.
            --numbers decimal|double|json-number (default decimal); integers are Int.
            For data: --framing document|values|ndjson (default values);
            --enum-limit N turns up to N strings that repeat into an enum;
            --formats uses Date, UUID and URL. Dates need an ISO 8601 coder.
            Where Swift has no matching type the member is a JSON value, with a
            comment that says why. For the elements of one array:
            swift-json stream array FILE | swift-json types --root-name Element

            """
        case "cbor": body = """
            Usage: swift-json cbor encode [INPUT] [--deterministic] [--numbers POLICY]
                   swift-json cbor decode [INPUT] [--deterministic] [OPTIONS]
            encode writes one JSON document as CBOR bytes, without a line end.
            --numbers says what happens to numbers that neither a CBOR integer nor a
            floating-point value holds: exact (default) uses tags 2 to 4, refusing
            fails, rounded takes the nearest floating-point value.
            --deterministic writes the shortest form with sorted keys (section 4.2.1);
            decode then refuses any other form.
            decode writes one CBOR item as JSON. Bytes, most tags, keys that are not
            text, undefined, NaN and infinities have no JSON form and fail.
            --substitute writes them as base64url text, content, digits and null.
            --notation writes diagnostic notation instead, which shows every item.
            --compact | --indent 0...8 | --tab  (default two spaces), --sort-keys

            """
        case "render": body = """
            Usage: swift-json render [INPUT] [OPTIONS]
            --format html|markdown|text (default html)
            HTML: --presentation static|interactive (default static)
            --theme system|light|dark --title TEXT
            --layout structured|syntax (default structured)
            --string-preview N | --full-values (default inspection: 512 scalars)
            --inline-formatting off|declared|automatic (default automatic)
            --value-previews off|standard (default standard; declared PNG/JPEG only)
            HTML-only options cannot be used with text or Markdown.
            --html PATH is shorthand for HTML --output PATH.
            Static HTML is expanded and script-free. Text/Markdown use real tabs;
            Markdown wraps exact JSON in a JSON code fence.

            """
        case "jsonpath": body = """
            Usage: swift-json jsonpath QUERY [INPUT] [OPTIONS]
            RFC 9535, not the Transform filter dialect. Exactly one strict JSON document;
            stdin by default. Compile before document input, evaluate after EOF.
            Emits compact JSON records {path,value}, LF-delimited, in occurrence order.
            --number-style preserved|normalized (default normalized) spells numbers.
            Paths are RFC 9535 normalized paths. Repeated matches remain repeated.
            Empty selection succeeds with no output. JSON null is an ordinary match.
            --output PATH uses the existing atomic installation; stdout can contain a
            prefix if a later output fails. Query syntax exits 3; input 5, resources 6.
            JSON and CLI limits share one cumulative work/retention ledger.

            """
        case "query": body = """
            Usage: swift-json query FILTER [INPUT...] [OPTIONS]
            -f/--filter-file PATH replaces FILTER. Default framing is values;
            --input-framing document|values|ndjson selects strict JSON framing.
            -n/--null-input, -s/--slurp, -R/--raw-input select bounded input modes.
            -n conflicts with -s; -R conflicts with explicit JSON framing.
            --arg NAME TEXT --argjson NAME JSON --rawfile NAME PATH
            --slurpfile NAME PATH; --args/--jsonargs capture remaining argv.
            -c/--compact-output | --indent 0...8 | --tab; -S/--sort-keys
            --number-style preserved|normalized; -a/--ascii-output
            -r/--raw-output | --raw-output0 | -j/--join-output
            -e/--exit-status uses the final semantic result only after complete EOF.
            --unbuffered awaits each complete record. Raw and ASCII modes conflict.
            Exact +,-,*,/,integral %, reductions, functions, paths, assignment,
            collections, scalar strings and format encoders share finite budgets.
            Repeating division fails unless --division-scale N --rounding half-even
            is explicit. No floating approximation, regex, modules or environment.
            first/short-circuit stops its generator; the job still checks input tails.

            """
        case "capabilities": body = """
            Usage: swift-json capabilities [--json]
            Lists what this build can do. Reads no input and changes nothing.
            --json writes one version 1 object: every command with its forms, operands
            and options (names, accepted values, defaults), exit statuses, limit
            profiles and the metric names that --limits-file accepts.

            """
        case "completions": body = """
            Usage: swift-json completions bash|zsh|fish
            Writes a completion script for the commands and options of this build:
              bash  eval "$(swift-json completions bash)"
              zsh   swift-json completions zsh > "${fpath[1]}/_swift-json"
              fish  swift-json completions fish > ~/.config/fish/completions/swift-json.fish
            Run it again after an update.

            """
        default: throw CLIError(.usage, "unknownHelpCommand")
        }
        return body + common
    }
    private static var commandList: String {
        CLICommandTable.commands.map { command in
            let name = command.usage.isEmpty ? command.name : command.name + " " + command.usage
            return name + String(repeating: " ", count: max(1, 16 - name.count)) + command.summary
        }.joined(separator: "\n")
    }
}
