// SPDX-License-Identifier: Apache-2.0

/// Completion scripts for bash (3.2 and later, as on macOS), zsh and fish, written
/// from ``CLICommandTable``. The scripts are static: completing starts no process.
package enum CLICompletions {
    package static func script(for shell: String) -> String? {
        switch shell {
        case "bash": bash
        case "zsh": zsh
        case "fish": fish
        default: nil
        }
    }

    private static var commands: [CLICommand] { CLICommandTable.commands }
    private static func options(_ command: CLICommand) -> [CLIOption] { command.options + CLICommandTable.commonOptions }
    private static func header(_ shell: String) -> String {
        "# \(shell) completion for swift-json \(CLIReleaseVersion.value), written by `swift-json completions \(shell)`.\n"
    }
    /// The words that may follow the command name, by position: `check`, then `openai-tool`.
    private static func words(_ command: CLICommand, after prefix: [String]) -> [String] {
        var result: [String] = []
        for form in command.forms where form.words.count > prefix.count && Array(form.words.prefix(prefix.count)) == prefix {
            if !result.contains(form.words[prefix.count]) { result.append(form.words[prefix.count]) }
        }
        return result
    }
    /// A fixed first operand, such as the shell name of `completions`.
    private static func operandWords(_ command: CLICommand) -> [String] {
        command.forms.first?.operands.first?.kind.words ?? []
    }

    // MARK: bash

    /// Walks the typed words once to find the command and the form, then offers option
    /// names, fixed values or form words. An empty answer falls back to file names.
    private static var bash: String {
        var names = "", values = "", forms = ""
        for command in commands {
            let all = options(command)
            names += "    \(command.name)) options='\(all.map { "--" + $0.name }.joined(separator: " "))' ;;\n"
            for option in all {
                guard case .value(let kind) = option.takes else { continue }
                if let words = kind.words { values += "    \(command.name):--\(option.name)) choices='\(words.joined(separator: " "))' ;;\n" }
            }
            let first = words(command, after: []) + operandWords(command)
            if !first.isEmpty { forms += "    \(command.name):) choices='\(first.joined(separator: " "))' ;;\n" }
            for word in first {
                let next = words(command, after: [word])
                if !next.isEmpty { forms += "    \(command.name):\(word)) choices='\(next.joined(separator: " "))' ;;\n" }
            }
        }
        func spellings(_ match: (CLIOption.Takes) -> Bool) -> String {
            var result: [String] = []
            for option in commands.flatMap(options) where match(option.takes) {
                for name in ["--" + option.name] + (option.short.map { ["-" + String($0)] } ?? []) where !result.contains(name) { result.append(name) }
            }
            return result.joined(separator: "|")
        }
        let valueOptions = spellings { if case .value = $0 { true } else { false } }
        let bindingOptions = spellings { if case .binding = $0 { true } else { false } }
        return header("bash") + """
        _swift_json() {
          local current="${COMP_WORDS[COMP_CWORD]}" command='' form='' pending='' skip=0 options='' choices='' word index
          COMPREPLY=()
          for ((index = 1; index < COMP_CWORD; index++)); do
            word="${COMP_WORDS[index]}"
            if ((skip > 0)); then
              # bash splits --name=value at the equals sign.
              if [[ "$word" == '=' ]]; then continue; fi
              skip=$((skip - 1))
              if ((skip == 0)); then pending=''; fi
              continue
            fi
            case "$word" in
            \(valueOptions)) pending="$word"; skip=1 ;;
            \(bindingOptions)) pending='binding'; skip=2 ;;
            -*) ;;
            *) if [[ -z "$command" ]]; then command="$word"; else form="$form${form:+ }$word"; fi ;;
            esac
          done
          if [[ "$current" == '=' ]]; then current=''; fi
          if [[ -z "$command" ]]; then
            COMPREPLY=($(compgen -W '\(commands.map(\.name).joined(separator: " ")) help --version --help' -- "$current"))
            return
          fi
          if [[ "$command" == 'help' ]]; then
            COMPREPLY=($(compgen -W '\(commands.map(\.name).joined(separator: " "))' -- "$current"))
            return
          fi
          if [[ -n "$pending" ]]; then
            case "$command:$pending" in
        \(values)    esac
          elif [[ "$current" == -* ]]; then
            case "$command" in
        \(names)    esac
            choices="$options"
          else
            case "$command:$form" in
        \(forms)    esac
          fi
          if [[ -n "$choices" ]]; then COMPREPLY=($(compgen -W "$choices" -- "$current")); fi
        }
        complete -o bashdefault -o default -F _swift_json swift-json

        """
    }

    // MARK: zsh

    /// Inside single quotes, with the characters `_arguments` treats specially escaped.
    private static func zshText(_ text: String) -> String {
        String(text.flatMap { character -> [Character] in
            switch character {
            case "'": Array("'\\''")
            case ":", "[", "]", "\\": ["\\", character]
            default: [character]
            }
        })
    }
    private static func zshAction(_ kind: CLIValueKind) -> String {
        switch kind {
        case .choice, .integer: "(" + kind.words!.joined(separator: " ") + ")"
        case .path: "_files"
        case .count, .text, .resource: " "
        }
    }
    private static func zshLabel(_ kind: CLIValueKind) -> String {
        switch kind {
        case .text(let name): name
        case .resource: "URI=PATH"
        case .path: "file"
        case .choice, .integer, .count: "value"
        }
    }
    private static func zshSpecs(_ option: CLIOption) -> [String] {
        let long = "--" + option.name, short = option.short.map { "-" + String($0) }
        let exclusion = option.repeats ? "*" : "(" + ([long] + (short.map { [$0] } ?? [])).joined(separator: " ") + ")"
        let text = "[" + zshText(option.summary) + "]"
        let argument: String, takesValue: Bool
        switch option.takes {
        case .nothing: (argument, takesValue) = ("", false)
        case .value(let kind): (argument, takesValue) = (":\(zshLabel(kind)):\(zshAction(kind))", true)
        case .binding(let kind): (argument, takesValue) = (":NAME: :\(zshLabel(kind)):\(zshAction(kind))", false)
        case .remainingArguments: (argument, takesValue) = (":*::argument: ", false)
        }
        return ["'\(exclusion)\(long)\(takesValue ? "=" : "")\(text)\(argument)'"] + (short.map { ["'\(exclusion)\($0)\(text)\(argument)'"] } ?? [])
    }
    private static var zsh: String {
        var cases = ""
        for command in commands {
            var specs = options(command).flatMap(zshSpecs)
            let first = words(command, after: [])
            if first.isEmpty {
                for (index, operand) in (command.forms.first?.operands ?? []).enumerated() {
                    specs.append("'\(operand.repeats ? "*" : String(index + 1)):\(operand.name):\(zshAction(operand.kind))'")
                }
            } else {
                specs.append("'1:form:(\(first.joined(separator: " ")))'")
                // The leading space keeps `_arguments` from inserting its own arguments.
                specs.append("'*::operand: _swift_json_operands \(command.name)'")
            }
            cases += "    \(command.name))\n      _arguments -s -S \\\n        " + specs.joined(separator: " \\\n        ") + " ;;\n"
        }
        var nested = ""
        for command in commands {
            for word in words(command, after: []) {
                let next = words(command, after: [word])
                if !next.isEmpty { nested += "    \(command.name):\(word)) if ((CURRENT == 2)); then compadd -- \(next.joined(separator: " ")); return; fi ;;\n" }
            }
        }
        let list = commands.map { "    '\($0.name):\(zshText($0.summary))'" }.joined(separator: "\n")
        return "#compdef swift-json\n" + header("zsh") + """
        _swift_json_operands() {
          case "$1:${words[1]}" in
        \(nested)  esac
          _files
        }
        _swift_json() {
          local context state state_descr line curcontext="$curcontext"
          typeset -A opt_args
          local -a commands
          commands=(
        \(list)
            'help:Show the options of a command.'
          )
          if ((CURRENT == 2)); then
            _describe -t commands 'swift-json command' commands
            compadd -- --version --help
            return
          fi
          shift words
          ((CURRENT--))
          case "${words[1]}" in
            help) _describe -t commands 'swift-json command' commands ;;
        \(cases)  esac
        }
        if [[ "${funcstack[1]}" == '_swift-json' ]]; then _swift_json "$@"; else compdef _swift_json swift-json; fi

        """
    }

    // MARK: fish

    private static func fishText(_ text: String) -> String {
        "'" + String(text.flatMap { $0 == "'" || $0 == "\\" ? ["\\", $0] : [$0] }) + "'"
    }
    private static var fish: String {
        var lines = ["complete -c swift-json -n __fish_use_subcommand -f"]
        for command in commands {
            lines.append("complete -c swift-json -n __fish_use_subcommand -a \(command.name) -d \(fishText(command.summary))")
        }
        lines.append("complete -c swift-json -n __fish_use_subcommand -a help -d 'Show the options of a command.'")
        lines.append("complete -c swift-json -n __fish_use_subcommand -l version -d 'Show this build.'")
        lines.append("complete -c swift-json -n '__fish_seen_subcommand_from help' -f -a '\(commands.map(\.name).joined(separator: " "))'")
        for command in commands {
            // Asks for the first word, so a file named like a command does not match.
            let active = "__swift_json_command_is \(command.name)"
            let first = words(command, after: []) + operandWords(command)
            if !first.isEmpty {
                lines.append("complete -c swift-json -n '\(active); and not __fish_seen_subcommand_from \(first.joined(separator: " "))' -f -a '\(first.joined(separator: " "))'")
            }
            for word in first {
                let next = words(command, after: [word])
                if !next.isEmpty {
                    lines.append("complete -c swift-json -n '\(active); and __fish_seen_subcommand_from \(word); and not __fish_seen_subcommand_from \(next.joined(separator: " "))' -f -a '\(next.joined(separator: " "))'")
                }
            }
            for option in options(command) {
                var line = "complete -c swift-json -n '\(active)"
                if let forms = option.forms { line += "; and __fish_seen_subcommand_from \(forms.joined(separator: " "))" }
                line += "' -l \(option.name)"
                if let short = option.short { line += " -s \(short)" }
                switch option.takes {
                case .nothing, .remainingArguments: break
                case .value(let kind):
                    if let words = kind.words { line += " -x -a '\(words.joined(separator: " "))'" }
                    else if kind == .path { line += " -r -F" }
                    else { line += " -x" }
                case .binding: line += " -x"
                }
                lines.append(line + " -d \(fishText(option.summary))")
            }
        }
        return header("fish") + """
        function __swift_json_command_is
          set -l words (commandline -opc)
          test (count $words) -ge 2; and test $words[2] = $argv[1]
        end

        """ + lines.joined(separator: "\n") + "\n"
    }
}
