# ADR 0002: JSONC as an opt-in input dialect

- Status: accepted for 2.0.0 ([#140](https://github.com/ThorFuchs/Swift-JSON/issues/140))

## Context

Configuration files are often written as JSONC: JSON with `//` and `/* */`
comments and trailing commas (VS Code settings and themes, `tsconfig.json`,
`devcontainer.json`). Swift-JSON's rule is one strict grammar and no permissive
parsing. Users had to strip comments with ad-hoc text tools, which breaks
positions and is easy to get wrong inside strings.

## Decision

1. `JSONSyntax` names the accepted input dialect. `.strict` (RFC 8259) stays the
   default of every API; `.jsonc` turns on comments and trailing commas, and each
   flag can be set alone.
2. The dialect follows Microsoft's `jsonc-parser` without its error recovery:
   comments are whitespace and never join tokens (`1/**/2` is two values), a
   line comment ends before LF or CR, block comments do not nest, comment text
   must be valid UTF-8, and an open block comment fails with the new
   `JSONFailure.Code.unterminatedComment` at its `/*`. One trailing comma may
   close a non-empty array or object; `[,]`, `{,}` and `[1,,]` stay errors.
3. One grammar implementation per parser: the complete-buffer parser and the
   streaming token machine both take the dialect, and a differential test keeps
   their results and failure offsets identical. Documents, source maps, Codable
   decoding, `JSONStreaming` and the CLI (`--jsonc`) all reach it.
4. Output is always strict JSON. JSON5, NDJSON comments and RFC 7464 comments are
   out of scope; record framing stays strict.
5. The additions are source-compatible: existing initializers keep their
   signatures and new overloads take `syntax:`.

## Consequences

Strict parsing is unchanged byte for byte. Adding a `JSONFailure.Code` case is
source-breaking for exhaustive client switches, which is acceptable in 2.0.0.
