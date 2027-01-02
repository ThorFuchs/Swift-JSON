# Swift-JSON developer kit

Kit **0.6.0** is the source in this repository. It targets released
**Swift-JSON 2.2.0** and **Swift-JSON-Macros 2.1.0**. The kit has its own version. It
supplies consumer instructions and examples; the library API is unchanged.
Kit 0.6.0 has no download release yet; publishing `developer-kit-v0.6.0` is a separate
maintainer decision. Kits 0.2.0 to 0.5.0 were never published as downloads.

The previous **0.1.0 preview**, pinned to library 1.6.1, remains available from its
[dedicated download release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/developer-kit-v0.1.0).

The kit supplies one focused `swift-json` skill: identify an application's actual
dependency, choose the smallest version-matched public products, implement exact
JSON behavior and verify it in that consumer. It also guides the move of a consumer
from 1.x to 2.x. It contains no connector, server,
hook, API-key setup, telemetry or automatic download/execution helper.
The root library package, product graph and deployment floors are unchanged.

## Install in Claude Code

This repository is a Claude Code plugin marketplace. In a Claude Code session:

```text
/plugin marketplace add ThorFuchs/Swift-JSON
/plugin install swift-json@swift-json
```

Claude Code 2.1.275 and later also take both steps in one line:
`/plugin install swift-json --marketplace ThorFuchs/Swift-JSON`.

The root [marketplace file](../.claude-plugin/marketplace.json) lists the plugin
from `./plugins/swift-json`; its [Claude Code manifest](../plugins/swift-json/.claude-plugin/plugin.json)
carries the same name, version and description as the portable manifest. The skill
is discovered from `skills/swift-json`. Both commands persist user settings, so
they are the user's action. The marketplace reads the default branch of this repository,
so a merged kit change reaches users with their next marketplace update, without a download
release. `claude plugin validate .` and `claude plugin validate ./plugins/swift-json` check
the manifests, not a useful result.

## Use with Codex

For a standalone trial, copy `plugins/swift-json/skills/swift-json` (or the
standalone skill ZIP's `swift-json` folder) to `.agents/skills/swift-json` in an
**isolated disposable consumer workspace**. Start a fresh Codex context there
and invoke `$swift-json`. Keep the library's contributor AGENTS.md separate from
this optional consumer skill. Do not install into a personal/global directory
merely to author or validate the kit.

For a plugin discovery trial, place the plugin folder in a disposable workspace
at `plugins/swift-json` and follow the official
[repo marketplace example](https://developers.openai.com/plugins/build/plugins#install-a-local-plugin-manually)
with source.path `./plugins/swift-json`. The portable root `plugin.json` uses fixed
skills/ discovery and needs no compatibility overlay. Kit 0.1.0's Codex CLI
0.162.0-alpha.17.2 discovery observation has not been repeated for 0.6.0.

## Contents and compatibility

The canonical [skill](../plugins/swift-json/skills/swift-json/SKILL.md) lives under
the portable [plugin manifest](../plugins/swift-json/plugin.json) and the Claude
Code manifest. The same skill bytes produce a standalone distribution. Supporting
references are progressively loaded; assessment criteria are excluded from both
archives. The [compatibility/source map](../plugins/swift-json/skills/swift-json/references/compatibility.json)
binds the exact 2.2.0 commit `1423940e` to forty-seven recipes, and the Macros 2.1.0
commit `fd738c9a` to three, with immutable source hashes.

Release 2.2.0 has fifteen libraries; swift-json is a separate executable. The
[version reference](../plugins/swift-json/skills/swift-json/references/versions.md)
records which release added which API, and the
[migration reference](../plugins/swift-json/skills/swift-json/references/migration.md)
maps 1.x names and behavior to 2.x. With them the skill keeps a consumer on its resolved
version, does not upgrade a dependency silently and does not claim that unfamiliar
revisions were qualified by testing another version.

Compilation requires a local executor, Swift 6.2+ and language mode 6. Deployment
minimums are macOS 15, iOS/iPadOS 18, tvOS 18, watchOS 11 and visionOS 2. Linux/WASI
retain their separately documented qualified scopes. An informational host can use the
guidance without being able to run Swift. Successful discovery does not prove
installation, useful execution or every host/platform combination.

## Validate and package

`python3 -B Scripts/ci.py --lane docs` runs the kit checks with the
documentation build. They can also run alone from a checkout:

```sh
python3 -B Tools/DeveloperKitAcceptance/test_kit.py
python3 -B Scripts/validate_developer_kit.py
python3 -B Scripts/package_developer_kit.py --output /absolute/new/kit-a
python3 -B Scripts/package_developer_kit.py --output /absolute/new/kit-b
```

The validator checks the kit's content, not a diff: the exact payload file set,
both host manifests and their agreement, the repository marketplace entry, skill
frontmatter and links, the absence of private paths and untested Swift fences,
both consumers' imports, exact pins and recipe markers, and every
local hash. When the pinned commit is present locally (CI checks out full
history) it regenerates the compatibility map from that commit's bytes and
requires an exact match; otherwise it reports that comparison as not run.
After changing a kit file, run `validate_developer_kit.py --write-compatibility`
to refresh the map, then review the diff.

Each package directory contains `swift-json-plugin-0.6.0.zip`,
`swift-json-skill-0.6.0.zip` and `ASSETS.json`. ZIP members have stable order,
timestamps and modes; compare both builds' bytes. Each ZIP has a self-excluded
member manifest. The standalone skill payload is byte-identical to the plugin's
skills/swift-json subtree. Supply `--plugin-zip PATH --skill-zip PATH` to verify
both distributions against the canonical files. For complete metadata-schema
validation, pass a local copy of the
[Agent Plugins 1.0.0 schema](https://agent-plugins.org/schemas/1.0.0/plugin.schema.json)
with `--schema PATH` in an environment with jsonschema installed. Static
validation does not prove semantic correctness, installation or agent usability.

## Execute the public recipes

The [recipe index](../plugins/swift-json/skills/swift-json/references/recipes.md)
points to two executable Swift sources. The main consumer imports all fifteen libraries.
Thirty recipes cover the capabilities that 1.x already had, in their 2.x form: exact
values, conversion, schema verdicts, streaming, inspection, stores, transforms, DSLs,
canonical JSON, envelopes, differences, queries and diagnostics. Seventeen cover what
1.13 to 2.2 added: `JSONSHA256`, `JSONHTMLPreviewModel`, JSONC, literals and subscripts,
Foundation-style coders, direct models, cancellation as `JSONFailure`, byte and async
input, Foundation graphs, the Foundation Models schema check, computed changes, I-JSON,
commands as a library, schema inference, Swift type generation, provider schemas and
earlier drafts. The macro consumer covers `@JSONCodable`, `#json`, `#jsonPath` and
`@JSONSchema`. The recipes assert refusals and boundaries, not only successful results.

With the supported native toolchain selected, run:

```sh
python3 -B Tools/DeveloperKitAcceptance/run_recipes.py --output /absolute/new/recipe-run
```

This command writes the source copy and isolated SwiftPM cache/config/security/
scratch plus logs and receipt.json. The new directory must be outside every Git
checkout. It resolves both public HTTPS packages at their exact versions, checks the
effective mirror absence, resolved revisions/trees, product inventories, the empty root
dependency graph, source-map hashes and the tagged CLI identity. It executes the behavior
assertions in Debug and Release; failure exits nonzero. A path dependency does not
substitute for this test. It runs on macOS and Linux; the Developer Kit exact-tag
workflow runs it on macOS. A Linux run says nothing about Apple platforms.

Finite quotas remain cumulative within their documented invocation. Separate
public calls do not create an application-wide ledger automatically. Diagnostic
completeness is distinct from schema validity, and logical retained bytes are
distinct from process RSS or caller instruction quotas.

## Maintain and review

Authoring guidance was refreshed on **2026-10-18** from official OpenAI
[plugin packaging](https://developers.openai.com/plugins/build/plugins),
[skill authoring](https://developers.openai.com/plugins/build/skills) and
[standalone skills](https://learn.chatgpt.com/docs/build-skills) documentation,
and on **2026-11-11** from the Claude Code
[plugin manifest](https://code.claude.com/docs/en/plugins/manifest-reference),
[marketplace](https://code.claude.com/docs/en/plugins/marketplace-reference) and
[skills](https://code.claude.com/docs/en/skills) references. The marketplace
description sits under `metadata` because older Claude Code releases reject a
top-level `description`.

Record actual tool/host versions, commands, exits, source/kit hashes and
limitations with each candidate. Forward-test the
[evaluation cases](../Tools/DeveloperKitAcceptance/evaluation_cases.json) in fresh
contexts without supplying hidden rubrics; compile resulting coding artifacts.
Keep deterministic recipe assertions distinct from agent-use observations and
host discovery distinct from installation. The focused
[acceptance harness](../Tools/DeveloperKitAcceptance/README.md) explains this boundary.
The library-source archive includes `plugins/swift-json/` and `.claude-plugin/`;
other plugin subtrees need their own explicit archive-policy review.
Existing compiler/performance/platform holds retain their previous scope; this
kit does not reopen or promote them.
