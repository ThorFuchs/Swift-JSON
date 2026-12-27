# ADR 0023: Schema references resolve without Foundation

- Status: accepted for 2.2.0 (issue #158)

## Context

`JSONSchemaURI` left the resolution of a relative `$id` or `$ref` to Foundation's `URL`.
A comparison on Linux (Swift 6.4.1) with the 42 examples of RFC 3986 section 5.4, 12 further
cases and about 108,000 generated references gave these differences:

- `URL` returns nothing for an empty reference. `"$ref": ""` is valid and names the whole
  resource, but the schema was rejected with `identifier`.
- For a base such as `urn:a:b`, `URL` resolves `x/..` to `urn:`. The algorithm of the RFC
  gives `urn:/`.

Older versions of Foundation also resolved `#/$defs/value` against a URN wrongly (#80), so
the result could depend on the platform.

## Decision

1. `JSONSchemaURIResolution` implements RFC 3986 section 5.2 on the checked bytes. The
   syntax check before it and the normalization after it stay as they were.
2. A path without an authority that would start with `//` is written with `/.` in front.
   Otherwise `..//c` against `tag:e.test,2026:a/b` would read as the host `c`.

## Consequences

- The same result on every platform, and an empty reference works.
- The peak of retained bytes rises by up to three bytes in the recorded cases.
