# ADR 0022: Provider profiles for Anthropic, Gemini and MCP

- Status: accepted for 2.2.0 (issue #230)

## Context

ADR 0007 made the provider profile an open type, so that further providers can follow.
Each provider documents its own subset of JSON Schema, and the subsets differ: Anthropic
refuses `minimum`, Gemini enforces it, and Gemini ignores `allOf` without an error.

## Decision

1. Four profiles: `anthropic.messages.output-format.v1`, `anthropic.messages.strict-tool.v1`,
   `gemini.interactions.response-format.v1` and `mcp.tools.definition.v1`. The revision is
   the day on which the documentation was read, for MCP the version of the specification.
2. The sources are:
   - <https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules>,
     the rules for models after Claude 5.5, and for tool names
     <https://platform.claude.com/docs/en/agents-and-tools/tool-use/define-tools>
   - <https://aistudio.google.com/docs/structured-output>, and the API description
     (revision 20261223) for `$ref` with other keywords
   - <https://modelcontextprotocol.io/specification/2026-07-28/server/tools>
3. A keyword that a service accepts without enforcing is an issue of its own,
   `unenforcedKeyword`, and makes the schema incompatible. Otherwise a rule would be lost
   without anyone noticing, which is what the check is for.
4. What the documentation does not mention is reported as unverified, also `$schema`.
   Nothing is removed from the schema.
5. Recursion is judged per profile. Anthropic supports none. Gemini supports it where an
   optional member, a union or a list that may be empty can end it. MCP allows it, and
   only a loop that contains no value is reported.
6. Fragments of the Anthropic and Gemini formats have no name. They get their own
   `fragment(_:registry:)`, and passing a name throws instead of dropping it.
7. Gemini function declarations have no profile. Their documentation says only that a
   subset of the OpenAPI schema is supported, which is too little for rules.

## Consequences

- A change in a provider's documentation leads to a new profile version, never to a
  different result of an existing one.
- MCP recommends its rule for tool names. The profile requires it.
