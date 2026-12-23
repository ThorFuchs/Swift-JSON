# ADR 0014: Merge patch generation and key-matched array differences

- Status: accepted for 2.1.0 (issues #167, #204 and #161)

## Context

`JSONPatch.difference` compares arrays by position, so reordering records rewrites
every element. `JSONMergePatch` could be applied but not computed. The CLI had no
command for either.

## Decision

1. `JSONPatch.difference` gains an overload with `matching: JSONArrayMatching`
   (`.position` or `.key(name)`). It is a parameter, not a field of
   `JSONPatchOptions`, because those options also configure applying a patch. A struct
   with factories leaves room for other strategies. The existing method and its
   output do not change.
2. Key matching applies per array and only when every element on both sides has a
   unique string or number under the key. Otherwise that array falls back to position.
   A failure would make the option unusable for documents that mix record lists with
   plain arrays.
3. Moves keep a longest increasing subsequence in place, which gives the fewest moves.
4. `JSONMergePatch.difference` fails with `JSONFailure.Code.unrepresentableNull` when
   the target needs a null member that the source lacks. RFC 7396 would delete it.
   The error has no path, because `JSONFailure` never retains input text.
5. `swift-json diff` writes either format. Differences exit 0. `diff --check` (#161)
   exits 1 instead and still writes the patch, so a CI log shows the difference.
   With `--merge` it compares the documents themselves, because the merge patch
   between equal non-objects is not empty. `patch --merge` applies a merge patch: an
   option rather than a command, matching `diff --merge`.
6. The HTML difference view keeps comparing by position. Showing moves needs its own
   presentation.

## Consequences

- Consumers of the shared `JSONDifferenceWalker` see moves only when they pass a key.
- A wrong or misspelled key is not an error; the result is the positional patch,
  which is still correct but larger.
