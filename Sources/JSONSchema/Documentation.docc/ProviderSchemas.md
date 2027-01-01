# Prepare provider schema fragments

Use explicit provider profiles to check an offline schema and preserve its declarations.

```swift
import JSON
import JSONSchema

let document = try JSONSchemaDocument(JSONParser().parse(
    #"{"type":"object","properties":{"topic":{"type":"string"}},"required":["topic"],"additionalProperties":false}"#
))
let bridge = JSONProviderSchema(profile: .openAIResponsesFormatV1)
let checked = try JSONOperationReport.collecting { statistics in try bridge.check(document, statistics: &statistics) }
if checked.result.isCompatible {
    let fragment = try JSONOperationReport.collecting { statistics in try bridge.fragment(document, name: "summary", statistics: &statistics) }
    // The caller inserts fragment.result at Responses text.format.
    // statistics reports this complete helper operation's cumulative work.
    _ = fragment.statistics[.workUnits]
}
```

A profile names the provider, the API purpose and a frozen rule revision. Use a
separate `.openAIResponsesFunctionV1` facade with the same
``JSONProviderSchema/fragment(_:name:description:registry:)`` call for flat function tools.
``JSONSchemaProviderProfile`` is an open type: profiles for further providers can be added
in later releases without breaking `switch` statements, and a profile this release does
not implement throws ``JSONSchemaProviderFailure/unsupportedProfile``.
These helpers construct native JSON; they never make requests, read credentials or
select a model. ``JSONProviderSchema/fragmentBytes(_:name:description:registry:)`` uses
the same strict native writer and preserves exact number lexemes. Every compound method
with `statistics:` accounts
for compilation, profile checking, metadata, envelope and any owned output copies in
one finite operation. Separate public calls have separate budgets; carry remaining
work explicitly, and end the application operation if a stage throws.

## Profiles of other providers

| Profile | Fragment | Source |
|---|---|---|
| ``JSONSchemaProviderProfile/anthropicMessagesFormatV1`` | Messages `output_config.format` | [Schema rules](https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules), read 2026-12-26 |
| ``JSONSchemaProviderProfile/anthropicMessagesToolV1`` | One Messages tool with `strict: true` | The same rules |
| ``JSONSchemaProviderProfile/geminiInteractionsFormatV1`` | Interactions `response_format` | [Structured output](https://aistudio.google.com/docs/structured-output), read 2026-12-26 |
| ``JSONSchemaProviderProfile/mcpToolV1`` | One tool of a `tools/list` result | [Tools](https://modelcontextprotocol.io/specification/2026-07-28/server/tools), version 2026-07-28 |

The formats of Anthropic and Gemini have no name, so they use another call:

```swift
let format = try JSONProviderSchema(profile: .anthropicMessagesFormatV1).fragment(document)
let tool = try JSONProviderSchema(profile: .mcpToolV1).fragment(document, name: "create_order")
```

An issue says how the service treats a declaration. ``JSONSchemaProviderIssueCode/unsupportedKeyword``
is documented as refused. ``JSONSchemaProviderIssueCode/unenforcedKeyword`` is accepted, but the
model is not held to it, so the application has to check the value. An issue with
``JSONSchemaProviderIssue/unverified`` is about something the documentation does not mention,
such as `$schema`. All of them make the schema incompatible.

Not checked are limits on size and complexity, additional limits of older models, and
conflicts between the branches of `allOf` beyond their types.

## The strict OpenAI profiles

Optional means absent; nullable means a present null. These profiles require all
properties to be required and objects to declare a properties map and be closed. They reject incompatible schemas
instead of adding required/default/null or dropping constraints. Native compilation,
profile compatibility and remote service acceptance are different outcomes.
``JSONSchemaProviderCompatibility`` retains bounded typed paths and an explicit
truncated flag. Zero issue capacity cannot turn an incompatible check into success.
Thrown resource, cancellation, IO and compilation failures are never compatibility false.

### Optional properties

``JSONStrictSchema`` makes the rewrite on request, and undoes it in the answer. An optional
property becomes required and accepts `null`, which then stands for "absent":

```swift
let declared = try JSONSchemaDocument(JSONParser().parse(
    #"{"type":"object","properties":{"title":{"type":"string"},"note":{"type":"string"}},"required":["title"],"additionalProperties":false}"#
))
let strict = try JSONStrictSchema(declared)
let format = try JSONProviderSchema(profile: .openAIResponsesFormatV1).fragment(strict.document, name: "entry")

let answer = try JSONParser().parse(#"{"title":"Pasta","note":null}"#)
let entry = try strict.restore(answer)   // {"title":"Pasta"}
```

A property that accepts `null` in the declared schema keeps it: there a `null` in the answer
is a value and stays. ``JSONStrictSchema/restore(_:limits:)`` checks the answer against the
rewritten schema and the result against the declared one. Schemas with optional properties and
declarations that depend on which members are present, such as `maxProperties` or `allOf`, are
refused with their location. An object without properties, such as a tool without parameters,
gets an empty `required`. ``JSONStrictSchema/changes`` lists every difference.

The frozen 2026-10-15.v1 base-model subset supports explicit object roots, selected
primitives/constraints, local definitions, anyOf and productive local recursion.
External references may be resolved only from an explicit registry, and remain
incompatible for export because there is no bundling policy. Unknown/unverified
keywords and unsupported combinations prevent strict export. No fine-tuned-model
support or universal provider equivalence is inferred. Conservative UTF-8 and finite
graph/depth policies are local rules; they do not define the service's character units.
Both names use an explicit ASCII/64-byte admission policy; the function policy is a
separate conservative local restriction. Full tables and source dates are in the
repository's Release1.4/ProviderProfiles.json contract.

The application owns completion. Handle transport failures, refusals and incomplete
responses first. Parse only completed output text with JSONParser, then validate the
instance against its independently compiled native plan. Invalid instances and thrown
operational failures remain distinct. A syntactically valid streamed prefix is not a
completed response. No event-envelope client or Apple model session is provided.

Public runnable examples and14 behavior checks live in
Tools/CLIQualification/Sources/ProviderConsumer. Apple GenerationSchema/DynamicGenerationSchema
bridges are a separate qualification slice and are not exposed by this increment.
