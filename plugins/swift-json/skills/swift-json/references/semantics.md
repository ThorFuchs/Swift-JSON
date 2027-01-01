# Semantics and limits

The tagged public engine is authoritative. The compatibility map binds each
recipe to exact upstream declarations and their byte hashes.

JSONNumber represents bounded exact decimals. Parse decimal text directly;
binary64 cannot preserve all integers above 2^53 or decimal 0.1 exactly.
`Double(jsonNumber:)` defaults to exact conversion and rejects 0.1.
`policy: .rounded` makes finite rounding an explicit caller decision.
`JSONNumber.fromFiniteDouble(_:)` adopts a finite Double's printed decimal meaning,
not its complete binary rational. JSONWriter's default normalized number text is
exact and plain: `0.1`, `100`, an exponent only beyond 21 integer digits or below
10^-6. `numberStyle: .preserved` keeps an admitted original lexeme.
`JSONNumber.isFloatingPoint` tells `2.0` from `2`; equality does not.
Native Codable does not route through a Foundation JSONSerialization/JSONEncoder
bridge. A Swift float literal is already a binary Double, so there is none for JSON:
write `JSONNumber(parsing: "0.1")`.

String/key identity compares decoded Unicode scalars. U+00E9 and U+0065 U+0301
remain distinct. Swift String Dictionary behavior must not replace this identity.
Checked JSONObject admission rejects exact duplicate keys. Source insertion order
is preserved by iteration/writing; exact object equality ignores member order.
JSONPresence distinguishes absent, null and value. Null does not mean removal.
`JSONInspectionBatch.optionalValues` maps only an absent member or an index past
the end to nil; explicit null is `.some(.null)`. Because JSON accepts the nil
literal as null, test missing with `if let`, `switch` or `== .none`.

Store IDs are declared per collection. String IDs compare by decoded scalars;
integer IDs compare by exact mathematical value, so 7, 7.0 and 7e0 are one ID
and values beyond 2^53 stay exact. A string never matches an integer ID.

Each owned operation admits inputs and checks finite work and logical capacity.
Nested work within that operation is cumulative, including failed schema branches,
regex work, Patch intermediate values and iterator-lifetime stream quotas.
Independent public calls have independent ledgers. A generator's preparation
and generate invocation are separate documented phases; certification and prior
failed candidate work share the generation ledger.

Do not translate logical retained bytes into RSS promises or interpret a callback
as having a caller instruction quota. Preallocated source chunks and values have
caller-owned allocations; the reader still checks admission and owned work.
All profiles are finite. Choose explicit ceilings, check cancellation, and retain
terminal failure instead of retrying the same input with reset quotas.

Schema `.isValid == false` is a completed ordinary invalid verdict. A work budget
failure throws JSONFailure with category resource and the violated metric. Cancellation
is a JSONFailure too, with `isCancellation`.
Best-effort diagnostic limits can yield diagnosticsComplete false with a completed
verdict; evaluation exhaustion never becomes an ordinary false verdict.
Annotation-only format and default metadata do not imply validation or mutation.
An immutable explicit registry is offline; it is not a network resolver.

NDJSON permits a final complete record without LF. Exhaust the iterator to nil;
strict syntax failures and initialized-iterator cancellation are terminal.
Earlier records survive but do not certify the rest. Root-array early yields
require later enclosing completion. Await sinks and respect exclusive iterators.

Located root-array spans are zero-based half-open UTF-8 byte offsets in the whole
stream, independent of chunking and excluding separators. They stay provisional
until `documentCompleted`, exactly like the elements.

Traversal complete/restricted/visitorStopped describe exploration, independently
of emission filtering. Shape evidence reports observed columns only; prefix
coverage states the examined and total rows and asserts nothing about the rest.
Batches admit the whole source once, keep caller order and repeats and publish
all results or throw. Store construction checks every declared link before a
store exists; follow returns the complete closure or a typed capacity failure.
Positions are bound to their store; a rebuilt store refuses old positions.
Transform executions and selections end at explicit EOF; a caught resource
failure is terminal and an early return from a selection is incompleteSelection.
A finite collection refusal throws rather than silently truncating. Physical and virtual scopes still admit the whole captured source.

JSONPatch stages edits; a later failure exposes no partial document. Distinguish
`.removed` from `.document(.null)`. JSONMergePatch returns a present JSON value.
JSONRendering's default formatted output escapes keys and values; data resembling an
HTML tag is not executable content. Other presentations have explicit policies.

## Exact interchange (1.10.0+)

Canonical bytes use RFC 8785 UTF-16 ordering and ECMAScript binary64 spelling.
Preserving rejects exact values that would change; rounding is opt-in. Envelopes
fix formatVersion 1, use Int64 schema versions, and hash canonical payload bytes
only. Digest integrity is not authentication or signing; type/version need their
own application trust and validation. Structural diffs are deterministic, not
minimal. The HTML difference uses the same exact comparison, a static CSP and
text markers. RFC 7464 framing is RS/JSON/LF; recovery counts malformed texts but
never suppresses resource/source/cancellation failures. Separate public calls
have separate budgets.

## Changes, schemas and types (2.1.0+)

`JSONMergePatch.difference` throws `unrepresentableNull` when the target needs a new or
changed null member. `matching: .key` applies to an array only when every element
in both documents is an object with a unique string or number under that key; any other
array is compared by position. Check the result by applying it.

The I-JSON profile refuses numbers that binary64 cannot hold and Unicode
noncharacters, with category interoperability. It is a check for other
implementations, not a stricter grammar.

An inferred schema is valid for all its samples. `1` infers integer, `1.0` number.
Closed objects, formats, enums, bounds and examples are options because they claim
more than the samples show or copy data into the schema. Type generation uses `JSON`
with a comment where Swift has no matching type, and generated types leave out nil
members when encoding, also those the schema requires as null.

Provider profiles separate declarations that a service refuses from those that it
accepts without enforcing. Their rules carry a revision date; services change.

## Reports, locations and complete results

Statistics describe successful operations, not failure receipts or a shared
application-wide budget. Typed locations preserve key/index kind; RFC 6901 text
deliberately does not. Do not treat projected diagnostic metadata as a wire format or
disclose locations without need. Complete collectors require EOF/completion and finite
retained results; upstream pulls or provider effects cannot be undone. Malformed
document numbers are located at the token start. The balanced input-byte ceiling is
not a capacity guarantee: number-heavy input can exhaust numeric work first. Tune both
numeric and total work ceilings only for trusted workloads; other caps still apply.
