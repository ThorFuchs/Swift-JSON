# ADR 0025: Built-in meta-schemas compiled into the library

- Status: accepted for 2.3.0

## Context

`JSONSchema` ships the nine official Draft 2020-12 meta-schemas as a SwiftPM resource
bundle (`Swift-JSON_JSONSchema.bundle` or `.resources`). Every compile looks the bundle
up through Foundation's `Bundle`, reads nine files, checks each against a SHA-256 pin
and copies it byte by byte before parsing. On Linux x86_64 a cold compile of `{}` in
a fresh process (Bowtie's benchmark shape) spends about 30% of its 34 million
instructions there.

The bundle also has to travel with every program: the CLI archive copies it, an
installed binary without its sibling fails with `schemaCompilation.metaSchema`, WASI
needs a preopened directory and a fixed argv[0], and Bowtie's harness image copies the
directory next to the binary. Three qualification scripts exist only to check those
failure modes.

## Decision

1. The vendored files stay the source of truth in
   `Sources/JSONSchema/Resources/Draft2020-12`, with `Provenance.json` (upstream commit,
   size and SHA-256 per file). They are excluded from the target, not packaged.
2. `Scripts/generate_builtin_metaschemas.py` writes
   `Sources/JSONSchema/Document/JSONSchemaBuiltinMetaSchemas.swift`: one raw string
   literal per file, byte for byte, with its identifier, size and pin. It refuses files
   that do not match `Provenance.json`; `--check` reports a stale output.
3. `JSONSchemaRegistry.loadBuiltins` parses the embedded text. It charges the caller's
   meter as before (documents, schema and input bytes, retained bytes, linear work for
   the copy, cancellation checkpoints); the per-byte charges become bulk charges.
4. Integrity moves from run time to test time: `BuiltinMetaSchemaTests` compares the
   embedded bytes with the vendored files and their SHA-256 pins, and checks that each
   meta-schema is valid against the official one.
5. The public API does not change. `JSONSchemaRegistry.draft2020_12(limits:)` and every
   compile behave as before, except that the missing-bundle and corrupt-file failures
   can no longer occur.

## Consequences

- A cold compile runs about 20% fewer instructions (`{}`: 34.4M to 27.6M; the OpenAPI
  3.1 schema: 190.0M to 183.0M). Repeat compiles in one process gain the same per
  compile.
- Programs are self-contained on every platform: no bundle to copy for the CLI, Bowtie
  or WASI, and no `Bundle` call in `JSONSchema`. The library grows by the 11 KB of text.
- A tampered file next to an installed binary is no longer a failure mode to guard
  against; changing the meta-schemas means changing the binary.
- Updating a meta-schema now means: replace the file, update `Provenance.json`, rerun
  the generator. The test fails if any step is missing.
- The qualification scripts check the new contract: no schema bundle is installed, and
  a copy of the binary alone, in another directory, compiles schemas.
