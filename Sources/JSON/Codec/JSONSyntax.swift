// SPDX-License-Identifier: Apache-2.0
/// The input dialect a parser accepts.
///
/// The default, ``strict``, is RFC 8259 and stays the default everywhere. ``jsonc``
/// accepts JSON with Comments as Visual Studio Code's `jsonc-parser` does: `//` line
/// comments, non-nesting `/* */` block comments and one trailing comma before `]` or
/// `}`. Comments count as whitespace: they may appear wherever whitespace may, never
/// inside a string or number, and never join two tokens (`1/**/2` is two roots).
/// Comment bytes are input bytes and count toward every input limit and work quota.
///
/// JSON5 and HJSON features (`#` comments, single quotes, unquoted keys, hexadecimal
/// numbers, `NaN`) are never accepted. Writing always produces strict JSON; comments
/// are not preserved. NDJSON and RFC 7464 text sequences always parse strictly.
public struct JSONSyntax: Sendable, Hashable {
    /// Accepts `//` line comments and `/* */` block comments as whitespace.
    public var allowsComments: Bool
    /// Accepts one comma after the last element of a non-empty array or object.
    /// `[,]`, `{,}` and `[1,,]` stay invalid.
    public var allowsTrailingCommas: Bool
    /// Creates a dialect; both extensions are off by default.
    ///
    /// - Parameters:
    ///   - allowsComments: Whether `//` and `/* */` comments count as whitespace.
    ///   - allowsTrailingCommas: Whether one trailing comma may close an array or object.
    public init(allowsComments: Bool = false, allowsTrailingCommas: Bool = false) {
        self.allowsComments = allowsComments; self.allowsTrailingCommas = allowsTrailingCommas
    }
    /// Strict RFC 8259 JSON: no comments, no trailing commas.
    public static let strict = JSONSyntax()
    /// JSON with Comments, compatible with Visual Studio Code's `jsonc-parser`:
    /// comments and trailing commas.
    public static let jsonc = JSONSyntax(allowsComments: true, allowsTrailingCommas: true)
}
