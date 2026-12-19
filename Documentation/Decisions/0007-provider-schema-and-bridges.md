# 0007: Neutral provider schema bridge and Foundation interop bridges

Status: accepted (2.0, issue #177)

## Context

The 1.x provider facade was named `OpenAIJSONSchemaBridge`, had a closed profile enum and
eight fragment methods (`responseFormat`/`functionTool` times JSON/Data/String). Adding a
profile for another provider would have meant a new type or a breaking enum case.
`JSONBridges` held five thin wrappers around `JSONNumber` API that core already offered.

## Decision

- `JSONProviderSchema(profile:limits:)` replaces the OpenAI-named facade. One
  `fragment` method (and `fragmentBytes`) builds what the profile describes.
- `JSONSchemaProviderProfile` is an open `RawRepresentable` struct like the failure codes
  (API01). Profiles this release does not implement throw `unsupportedProfile`. Profiles
  for further providers (Anthropic, Gemini, MCP tools) are additive in 2.x once their
  rules are researched and frozen.
- The checked numeric initializers (`FixedWidthInteger(jsonNumber:)`,
  `Double(jsonNumber:policy:)`, `Decimal(jsonNumber:policy:)`) move into core. The
  convenience members on `BinaryInteger` and `Double` are removed in favour of
  `JSONNumber(integer:)` and `JSONNumber.fromFiniteDouble(_:)`, so core adds no members
  to every integer.
- `JSONBridges` becomes Foundation interop: `JSON(foundationObject:limits:)` and
  `foundationObject(limits:)`. JSON's parser and writer remain the serialization
  authority; the bridge converts values only and admits results under finite limits.
