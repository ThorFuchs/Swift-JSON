# ADR 0016: I-JSON as an opt-in interoperability profile

- Status: accepted for 2.1.0 (issue #168)

## Context

Swift-JSON reads and writes numbers of any size exactly. Most receivers do not:
JavaScript reads `9007199254740993` as `9007199254740992` without an error. RFC 7493
(I-JSON) names the restrictions that make a message safe for such receivers. Strict
parsing already enforces three of them: valid UTF-8, unique decoded member names and
no unpaired surrogates, also not through `\u` escapes. Two were missing: numbers
beyond IEEE 754 binary64 (section 2.2) and Unicode noncharacters (section 2.1).

## Decision

1. `JSONInteroperability` is a set of requirements next to `JSONSyntax`, not part of
   it: a syntax widens the grammar, a profile refuses valid JSON. `.unrestricted` is
   the default everywhere, `.iJSON` holds the constraints of RFC 7493 section 2.
2. A number passes `.binary64` when reading it as binary64 and writing its shortest
   digits gives the same decimal. That is the rule of `JSONCanonicalWriter`'s
   `.preserving` policy, so a document that passes always has RFC 8785 bytes without
   rounding. `0.1` passes. `1152921504606846976` (2^60) does not, although binary64
   holds it exactly: JavaScript writes it back as `1152921504606847000`.
3. RFC 7493 says SHOULD NOT for such numbers. `.binary64Range` accepts lost digits and
   still refuses overflow to infinity and underflow to zero.
4. The object-or-array recommendation of section 4.1 is a separate property and off in
   `.iJSON`. The other recommendations of section 4 concern the meaning of a protocol's
   fields and stay with the application.
5. A profile never rounds, repairs or respells anything. Refusals have their own
   category `interoperability` with the codes `numberBeyondBinary64`, `noncharacter`
   and `scalarRoot`, and the byte offset of the token when reading.
6. The check sits in the two lexers and in the writers, so values, documents, Codable,
   direct models and streams give the same verdict; tests compare them.
7. On the command line `format`, `validate` and `stream` accept `--i-json`. It applies
   to the input documents, not to schemas or limits files. A refusal exits 5.

## Consequences

- Without a profile, results, reported counters and speed do not change.
- `JSONFailure.Category` and `Code` are open structs since 2.0, so the new values are
  source-compatible.
