#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Read-only content checks for the agent developer kit.

Validates the plugin payload, both host manifests, the repository marketplace,
the skill's links and the compatibility map. Recipe source hashes are verified
against the pinned library commit when its Git objects are available locally.
--write-compatibility regenerates the compatibility map (an explicit write).
Optional --schema needs a local jsonschema install and never downloads it.
"""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import stat
import subprocess
import zipfile

KIT_VERSION = "0.6.0"
LIBRARY_VERSION = "2.2.0"
STABLE = "1423940e2651737b601f52d991e07546a9546650"
TREE = "bbb0d81d5c13a79711faa6c9102b40e0de2e9e67"
REPOSITORY = "https://github.com/ThorFuchs/Swift-JSON"
MACRO_VERSION = "2.1.0"
MACRO_STABLE = "fd738c9aa6b4ed40d5d233acdb9502bb49088d36"
MACRO_TREE = "7f1a85c754de750df2ad2ca3624e187d8d99b543"
MACRO_REPOSITORY = "https://github.com/ThorFuchs/Swift-JSON-Macros"
MACRO_PRODUCT_ORDER = ["JSONMacros", "JSONPathMacros", "JSONSchemaMacros"]
PRODUCT_ORDER = ["JSON", "JSONSchema", "JSONSchemaExamples", "JSONStreaming", "JSONPatch", "JSONRendering", "JSONBridges",
                 "JSONInspection", "JSONTransform", "JSONValueDSL", "JSONSchemaDSL", "JSONPath", "JSONFoundationModels",
                 "JSONCommands", "JSONCodeGen"]
PRODUCTS = set(PRODUCT_ORDER)
DESCRIPTION = "Version-aware consumer assistance for ThorFuchs/Swift-JSON, targeting library " + LIBRARY_VERSION + "."
SKILL_FILES = {"SKILL.md", "LICENSE", "references/versions.md", "references/semantics.md", "references/recipes.md",
               "references/troubleshooting.md", "references/installation.md", "references/compatibility.json",
               "references/migration.md", "assets/macros-consumer/Package.swift",
               "assets/macros-consumer/Sources/MacrosConsumer/MacrosConsumer.swift",
               "assets/consumer/Package.swift", "assets/consumer/Sources/Consumer/Consumer.swift"}
PLUGIN_FILES = {"plugin.json", ".claude-plugin/plugin.json", "LICENSE"} | {"skills/swift-json/" + p for p in SKILL_FILES}
PORTABLE_KEYS = {"$schema", "name", "version", "description", "author", "repository", "license", "keywords"}
CLAUDE_KEYS = {"$schema", "name", "version", "description", "author", "homepage", "repository", "license", "keywords"}
MARKETPLACE = ".claude-plugin/marketplace.json"
MARKETPLACE_NAME = "swift-json"
# Each executable recipe marker binds to the tagged public declarations/DocC it relies on.
RECIPES = {
    "exact-presence": ["Sources/JSON/Codec/JSONParser.swift", "Sources/JSON/Codec/JSONWriter.swift",
                       "Sources/JSON/Documentation.docc/QuickEntryPoints.md", "Sources/JSON/Value/JSON.swift",
                       "Sources/JSON/Value/JSONObject.swift", "Sources/JSON/Reading/JSONReadCursor.swift"],
    "native-numbers": ["Sources/JSON/Number/JSONNumberConversions.swift",
                       "Sources/JSON/Number/JSONNumberProjections.swift",
                       "Sources/JSON/Documentation.docc/NumericFidelity.md"],
    "schema": ["Sources/JSONSchema/Compilation/JSONSchemaCompiler.swift",
               "Sources/JSONSchema/Evaluation/JSONSchemaValidator.swift",
               "Sources/JSONSchema/Output/JSONValidationResult.swift",
               "Sources/JSONSchema/Limits/JSONSchemaOptions.swift",
               "Sources/JSONSchema/Document/JSONSchemaRegistry.swift"],
    "examples": ["Sources/JSONSchemaExamples/JSONSchemaExampleGenerator.swift",
                 "Sources/JSONSchemaExamples/JSONSchemaExampleResult.swift",
                 "Sources/JSONSchemaExamples/Documentation.docc/VerifiedCandidates.md"],
    "streaming": ["Sources/JSONStreaming/NDJSON/NDJSONValueSequence.swift",
                  "Sources/JSONStreaming/Documentation.docc/CompletionAndBackpressure.md"],
    "navigation": ["Sources/JSONInspection/Navigation/JSONTraversal.swift",
                   "Sources/JSONInspection/Navigation/JSONTraversalTypes.swift",
                   "Sources/JSONInspection/Documentation.docc/Traversal.md"],
    "patch": ["Sources/JSONPatch/JSONPatch.swift", "Sources/JSONPatch/JSONPatchResult.swift",
              "Sources/JSONPatch/JSONMergePatch.swift"],
    "html": ["Sources/JSONRendering/JSONHTMLRenderer.swift",
             "Sources/JSONRendering/Documentation.docc/FormattedRendering.md"],
    "located-stream": ["Sources/JSONStreaming/JSONLocatedTopLevelArraySequence.swift",
                       "Sources/JSON/Document/JSONSourceMap.swift",
                       "Sources/JSONStreaming/Documentation.docc/CompletionAndBackpressure.md"],
    "shape-snapshot": ["Sources/JSONInspection/JSONShapeInspector.swift",
                       "Sources/JSONInspection/JSONShapeEvidence.swift",
                       "Sources/JSONInspection/JSONStructuralSnapshot.swift",
                       "Sources/JSONInspection/Documentation.docc/StructuralSnapshots.md"],
    "batch": ["Sources/JSONInspection/JSONInspectionBatch.swift",
              "Sources/JSONInspection/Documentation.docc/BoundedWorkflows.md"],
    "store": ["Sources/JSONInspection/Store/JSONConfiguredStore.swift",
              "Sources/JSONInspection/Store/JSONStoreProfile.swift",
              "Sources/JSONInspection/Store/JSONStoreQueries.swift",
              "Sources/JSONInspection/Documentation.docc/BoundedWorkflows.md"],
    "transform": ["Sources/JSONTransform/JSONTransformProgram.swift",
                  "Sources/JSONTransform/JSONTransformExecution.swift",
                  "Sources/JSONTransform/JSONTransformLimits.swift",
                  "Sources/JSONTransform/JSONTransformFailure.swift",
                  "Sources/JSONTransform/JSONTransformProgramDefinition.swift",
                  "Sources/JSONTransform/JSONTransformSelection.swift",
                  "Sources/JSONTransform/Documentation.docc/IndexedSelection.md"],
    "dsl": ["Sources/JSONValueDSL/JSONValueDSL.swift", "Sources/JSONSchemaDSL/JSONSchemaDSL.swift",
            "Sources/JSONSchemaDSL/Documentation.docc/AuthoredSchemas.md"],
    "canonical-json": ["Sources/JSON/Codec/JSONCanonicalWriter.swift",
                       "Sources/JSON/Number/JSONNumberCanonical.swift"],
    "versioned-envelope": ["Sources/JSON/Codec/JSONEnvelope.swift",
                           "Sources/JSON/Documentation.docc/VersionedEnvelopes.md"],
    "structural-difference": ["Sources/JSONPatch/JSONPatchDifference.swift",
                              "Sources/JSON/Value/JSONStructuralDifference.swift"],
    "visual-difference": ["Sources/JSONRendering/JSONHTMLDifference.swift",
                          "Sources/JSONRendering/Documentation.docc/DifferenceRendering.md",
                          "Sources/JSON/Value/JSONStructuralDifference.swift"],
    "text-sequence": ["Sources/JSONStreaming/TextSequence/JSONTextSequence.swift",
                      "Sources/JSONStreaming/TextSequence/JSONTextSequenceOptions.swift",
                      "Sources/JSONStreaming/TextSequence/JSONTextSequenceWriter.swift",
                      "Sources/JSONStreaming/Documentation.docc/TextSequences.md"],
    "jsonpath": ["Sources/JSONPath/PublicJSONPath.swift", "Sources/JSONPath/JSONPathEvaluator.swift",
                 "Sources/JSONPath/Documentation.docc/BoundedQueries.md"],
    "detailed-diagnostics": ["Sources/JSONSchema/Evaluation/JSONSchemaValidator.swift",
                             "Sources/JSONSchema/Output/JSONValidationOutputAdapter.swift",
                             "Sources/JSONSchema/Documentation.docc/JSONSchema.md"],
    "number-spelling": ["Sources/JSON/Number/JSONNumberSpelling.swift", "Sources/JSON/Number/JSONNumber.swift",
                        "Sources/JSON/Codec/JSONWritingOptions.swift",
                        "Sources/JSON/Documentation.docc/ExactValuesAndCoding.md"],
    "codec-statistics": ["Sources/JSON/Codec/JSONParser.swift", "Sources/JSON/Codec/JSONWriter.swift",
                         "Sources/JSON/Document/JSONDocument.swift",
                         "Sources/JSON/Diagnostics/JSONOperationReport.swift",
                         "Examples/DXBConsumer/Sources/DXBCore/main.swift"],
    "plan-statistics": ["Sources/JSONSchema/Compilation/JSONSchemaCompiler.swift",
                        "Sources/JSONSchema/Compilation/CompiledJSONSchema.swift",
                        "Sources/JSONPath/PublicJSONPath.swift", "Sources/JSONPatch/JSONPatch.swift"],
    "typed-location-diagnostic": ["Sources/JSON/Pointer/JSONPointer.swift",
                                  "Sources/JSON/Reading/JSONReadCursor.swift",
                                  "Sources/JSON/Diagnostics/JSONStructuredDiagnostic.swift",
                                  "Sources/JSON/Documentation.docc/LocationInterop.md",
                                  "Examples/DXCConsumer/Sources/DXCCore/main.swift",
                                  "Examples/DXCConsumer/Sources/DXCNavigation/main.swift"],
    "complete-collections": ["Sources/JSONStreaming/NDJSON/NDJSONValueSequence.swift",
                             "Sources/JSONStreaming/JSONTopLevelArraySequence.swift",
                             "Sources/JSONTransform/JSONTransformProgram.swift",
                             "Sources/JSONStreaming/Documentation.docc/CompleteCollection.md",
                             "Sources/JSONTransform/Documentation.docc/CompleteCollection.md",
                             "Examples/DXC0305Consumer/Sources/DXCCompleteStreaming/main.swift",
                             "Examples/DXC0305Consumer/Sources/DXCCompleteTransform/main.swift"],
    "rendering-presets": ["Sources/JSONRendering/JSONHTMLRenderingOptions.swift",
                          "Sources/JSONRendering/JSONHTMLRenderer.swift",
                          "Examples/DXC0305Consumer/Sources/DXCRenderingPresets/main.swift"],
    "numeric-error-location": ["Sources/JSON/Codec/JSONLexer.swift",
                               "Sources/JSON/Diagnostics/JSONStructuredDiagnostic.swift",
                               "Tests/JSONTests/Patch121NumericTests.swift"],
    "separated-scalar-eof": ["Sources/JSON/Codec/JSONTokenMachine.swift",
                             "Sources/JSONStreaming/JSONEventSequence.swift",
                             "Sources/JSONStreaming/JSONStreamingOptions.swift",
                             "Tests/JSONStreamingTests/Patch121NumericTests.swift"],
    "numeric-budget-tuning": ["Documentation/Architecture/ResourceLimits.md",
                              "Sources/JSON/Documentation.docc/JSON.md", "Tools/NumericCalibration/README.md",
                              "Tests/JSONTests/Patch121NumericTests.swift"],
    "sha256": ["Sources/JSON/Integrity/JSONSHA256.swift", "Sources/JSON/Codec/JSONCanonicalWriter.swift"],
    "preview-model": ["Sources/JSONRendering/JSONHTMLPreviewModel.swift",
                      "Sources/JSONRendering/Documentation.docc/NativePreviews.md"],
    "jsonc-input": ["Sources/JSON/Codec/JSONSyntax.swift", "Sources/JSON/Codec/JSONParsingOptions.swift"],
    "value-access": ["Sources/JSON/Value/JSONErgonomics.swift", "Sources/JSON/Number/JSONNumber.swift"],
    "foundation-coding": ["Sources/JSON/Coding/JSONFoundationStyle.swift",
                          "Sources/JSON/Coding/JSONCodingStrategies.swift",
                          "Sources/JSON/Coding/JSONValueEncoder.swift"],
    "direct-model": ["Sources/JSON/Direct/JSONDecodable.swift", "Sources/JSON/Direct/JSONEmitter.swift",
                     "Sources/JSON/Direct/JSONFieldTable.swift", "Sources/JSON/Direct/JSONReader.swift",
                     "Sources/JSON/Documentation.docc/DirectModelCoding.md"],
    "typed-cancellation": ["Sources/JSON/Errors/JSONFailure.swift", "Documentation/Migration/2.0.md"],
    "byte-streams": ["Sources/JSONStreaming/JSONByteChunk.swift", "Sources/JSONStreaming/JSONDecodedSequence.swift",
                     "Sources/JSONStreaming/JSONChunkSequence.swift", "Sources/JSONStreaming/JSONAsyncWriter.swift"],
    "foundation-graph": ["Sources/JSONBridges/FoundationObjects.swift"],
    "guided-generation": ["Sources/JSONFoundationModels/JSONGenerationSchemaProfile.swift",
                          "Sources/JSONFoundationModels/JSONGenerationFailure.swift",
                          "Sources/JSONFoundationModels/Documentation.docc/GuidedGeneration.md"],
    "computed-changes": ["Sources/JSONPatch/JSONArrayMatching.swift", "Sources/JSONPatch/JSONPatchDifference.swift",
                         "Sources/JSONPatch/JSONMergePatchDifference.swift",
                         "Sources/JSONPatch/Documentation.docc/ApplyingPatches.md"],
    "i-json": ["Sources/JSON/Codec/JSONInteroperability.swift", "Sources/JSON/Codec/JSONParsingOptions.swift"],
    "command-library": ["Sources/JSONCommands/JSONCommand.swift", "Sources/JSONCommands/JSONCommandResult.swift",
                        "Sources/JSONCommands/Documentation.docc/RunningCommands.md"],
    "schema-inference": ["Sources/JSONSchema/Inference/JSONSchemaInference.swift",
                         "Sources/JSONSchema/Documentation.docc/InferringSchemas.md"],
    "swift-types": ["Sources/JSONCodeGen/JSONSwiftGenerator.swift",
                    "Sources/JSONCodeGen/Documentation.docc/GeneratingTypes.md"],
    "provider-schema": ["Sources/JSONSchema/Providers/JSONProviderSchema.swift",
                        "Sources/JSONSchema/Providers/JSONSchemaProviderProfile.swift",
                        "Sources/JSONSchema/Documentation.docc/ProviderSchemas.md"],
    "earlier-drafts": ["Sources/JSONSchema/Limits/JSONSchemaOptions.swift",
                       "Documentation/Decisions/0024-earlier-draft-compatibility.md"],
}
# Frozen runtime acceptance inventory, independent of dynamic runner output.
CHECK_SITES = (
    'exact-integer', 'read-work', 'exact-write', 'strict-roundtrip', 'null', 'absent', 'scalar-keys',
    'duplicate-rejected', 'integer-bridge', 'exact-rejected', 'finite-rounding', 'roundtrip-text', 'schema-valid',
    'schema-invalid', 'schema-work', 'schema-operational', 'diagnostic-incomplete', 'packaged-registry',
    'example-certified', 'example-repeatable', 'example-independent-verdict', 'example-exact',
    'ndjson-final-no-newline', 'ndjson-terminal-eof', 'ndjson-provisional-record', 'ndjson-truncated',
    'ndjson-terminal-error', 'ndjson-cumulative-limit', 'ndjson-terminal-limit', 'physical', 'virtual',
    'coverage-restricted', 'coverage-stopped', 'navigation-cumulative-limit', 'patch-success', 'patch-failed-test',
    'patch-caller-preserved', 'root-removal', 'merge-patch', 'html-escaped-value', 'html-escaped-key',
    'html-inert-data', 'located-byte-spans', 'located-completed', 'located-truncated', 'shape-complete',
    'shape-observed-kinds', 'shape-null-vs-missing', 'shape-prefix-not-complete', 'snapshot-root', 'snapshot-value',
    'batch-ordered-repeats', 'batch-one-ledger', 'optional-null-is-value', 'optional-missing-is-nil',
    'batch-missing-throws', 'optional-wrong-kind-throws', 'batch-request-limit', 'store-built',
    'store-integer-exact', 'store-no-kind-conversion', 'store-scalar-ids', 'store-follow-complete', 'store-batch',
    'store-follow-capacity', 'store-owner-bound', 'store-dangling-refused', 'transform-exact',
    'transform-terminal-limit', 'select-indices', 'selection-incomplete', 'dsl-exact-keys', 'dsl-valid',
    'dsl-invalid', 'dsl-offline-missing-resource', 'jcs-equal', 'jcs-utf16', 'jcs-preserving', 'jcs-rounding',
    'envelope-pinned-digest-\\(version)', 'envelope-roundtrip-\\(version)', 'envelope-version-\\(version)',
    'envelope-corruption', 'diff-exact-equality', 'diff-application', 'diff-deterministic', 'diff-budget',
    'visual-static', 'visual-escaped', 'visual-markers', 'visual-download', 'seq-framing', 'seq-roundtrip',
    'seq-truncated', 'seq-recovery', 'seq-budget', 'path-ordered', 'path-values', 'path-typed', 'path-repeats',
    'path-syntax', 'path-budget', 'detailed-verdict', 'detailed-basic-parity', 'detailed-output',
    'detailed-output-bytes', 'detailed-budget', 'detailed-reuse', 'spelling-normalized', 'spelling-preserved',
    'spelling-constructed', 'spelling-equality', 'floating-identity', 'negative-zero', 'spelling-budget',
    'codec-parity', 'codec-accounting', 'codec-source-custody', 'codec-writer', 'codec-failure-keeps-statistics',
    'plan-basic', 'plan-detailed', 'plan-valid-reuse', 'plan-occurrences', 'plan-patch-removal', 'plan-patch-null',
    'typed-location-recovery', 'typed-source-coherence', 'diagnostic-location-opt-in',
    'diagnostic-original-authority', 'diagnostic-typed-adapter', 'complete-stream-values', 'complete-count-refusal',
    'complete-truncated-refusal', 'complete-transform-order', 'preset-static-exact', 'preset-interactive-default',
    'numeric-token-start', 'numeric-location-opt-in', 'numeric-standalone-unlocated', 'numeric-resource-identity',
    'scalar-eof-preserved', 'scalar-empty-tail', 'scalar-prefix', 'scalar-malformed-refusal',
    'scalar-malformed-terminal', 'scalar-truncated-prefix', 'scalar-truncated-refusal', 'scalar-truncated-terminal',
    'tuned-other-caps-preserved', 'tuned-accounting-preserved', 'tuned-numeric-work', 'numeric-inclusive-boundary',
    'numeric-adjacent-refusal', 'sha-one-shot', 'sha-incremental', 'sha-canonical', 'preview-preorder',
    'preview-color', 'preview-inline', 'preview-follows-options', 'jsonc-strict-default', 'jsonc-opt-in',
    'jsonc-unterminated', 'access-subscripts', 'access-null-vs-missing', 'access-description', 'access-lossy-double',
    'access-number-order', 'coding-strategies', 'coding-output', 'coding-one-liner', 'coding-model-failure',
    'direct-decode', 'direct-encode', 'direct-unknown-rejected', 'direct-missing', 'typed-open-codes',
    'typed-cancellation', 'bytes-input', 'bytes-append', 'bytes-decoded-stream', 'bytes-chunked-output',
    'graph-exact', 'graph-roundtrip', 'generation-admitted', 'generation-refused', 'changes-moved-record',
    'changes-matched-applies', 'changes-merge', 'changes-merge-null', 'i-json-accepted', 'i-json-refused',
    'command-output', 'command-invalid', 'command-failure', 'infer-required', 'infer-samples-valid',
    'infer-rejects-other', 'types-model', 'types-names', 'provider-fragment', 'provider-check', 'provider-refusal',
    'draft-refused-by-default', 'draft-dependencies',
)
# The three envelope assertion sites execute in two bounded loops. The runtime
# contract is the explicit version population in the public recipe, not a count
# inferred from the runner's output.
_ENVELOPE_SITE = CHECK_SITES.index(r"envelope-pinned-digest-\(version)")
_ENVELOPE_VALID = (1, 2147483647, 2147483648, 4294967295, 4294967296, 9007199254740991)
_ENVELOPE_INVALID = (0, 9007199254740992)
assert CHECK_SITES[_ENVELOPE_SITE:_ENVELOPE_SITE + 3] == (
    r"envelope-pinned-digest-\(version)", r"envelope-roundtrip-\(version)",
    r"envelope-version-\(version)")
CHECK_IDS = (CHECK_SITES[:_ENVELOPE_SITE]
             + tuple(name for v in _ENVELOPE_VALID for name in
                     (f"envelope-pinned-digest-{v}", f"envelope-roundtrip-{v}"))
             + tuple(f"envelope-version-{v}" for v in _ENVELOPE_INVALID)
             + CHECK_SITES[_ENVELOPE_SITE + 3:])

# The macro package is a separate repository, so its reviewed source hashes are frozen here
# and run_recipes.py compares them with the resolved checkout.
MACRO_RECIPES = {
    "macro-model": {
        "Sources/JSONMacros/JSONMacros.swift":
            "87282243c2bfd5de56eb10d447eac248a672d53ff05505859637db9e2149c311",
        "Sources/JSONMacros/Documentation.docc/MembersAndDefaults.md":
            "e60a5b3d3031027081d9b1e3effc47d84263c80fcce852ef9f6af92c6132898d",
        "Sources/JSONMacros/Documentation.docc/ComingFromCodable.md":
            "45ec0ed083bca6cb826d84478d4b61d747701ca59eb661f34163d5eb42d6211f",
    },
    "macro-literals": {
        "Sources/JSONMacros/Documentation.docc/CheckedLiterals.md":
            "6617ef72281b8fca3278072434dbc8ee968052ad57c8cbd51a7da1b9dd0bb62f",
        "Sources/JSONPathMacros/JSONPathMacros.swift":
            "d76637d3e917eac0c6d5fa91d91edc2b08c4f7610233068e0826a56b0ecfcfe0",
    },
    "macro-schema": {
        "Sources/JSONSchemaMacros/JSONSchemaMacros.swift":
            "6b2b89754400c19a6b7d9bcb3982fb9a4440e7d9ebf770fa104ae0d25af2c0bb",
        "Sources/JSONSchemaMacros/JSONSchemaConstraint.swift":
            "f6926aef776ffa29a08bbc020eb6797f0df4ba9910d7518bb7e0eeddb1e36453",
        "Sources/JSONSchemaMacros/Documentation.docc/DescribingTypes.md":
            "0276457792ed314d1eced45058a6bd861960c9e3d81d7181a32d01d93a2bfa4f",
    },
}
MACRO_CHECK_IDS = (
    'macro-decode', 'macro-encode', 'macro-unknown-rejected', 'macro-missing', 'macro-json-path', 'macro-jsonc',
    'macro-required', 'macro-description', 'macro-schema-valid', 'macro-schema-invalid',
)

CONSUMER = "assets/consumer/Sources/Consumer/Consumer.swift"
MACRO_CONSUMER = "assets/macros-consumer/Sources/MacrosConsumer/MacrosConsumer.swift"
MACRO_SUMMARY = "KIT_MACRO_RECIPES passed recipes=%d libraries=%d" % (len(MACRO_RECIPES), len(MACRO_PRODUCT_ORDER))
AUTHORING_SOURCES = [
    {"url": "https://developers.openai.com/plugins/build/plugins", "observed": "2026-10-18"},
    {"url": "https://developers.openai.com/plugins/build/skills", "observed": "2026-10-18"},
    {"url": "https://learn.chatgpt.com/docs/build-skills", "observed": "2026-10-18"},
    {"url": "https://code.claude.com/docs/en/plugins/manifest-reference", "observed": "2026-11-11"},
    {"url": "https://code.claude.com/docs/en/plugins/marketplace-reference", "observed": "2026-11-11"},
    {"url": "https://code.claude.com/docs/en/skills", "observed": "2026-11-11"},
]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def files(root):
    require(root.is_dir() and not root.is_symlink(), "ordinary directory required")
    result = {}
    for path in sorted(root.rglob("*")):
        require(not path.is_symlink(), "symlink refused: " + str(path))
        if path.is_file():
            result[path.relative_to(root).as_posix()] = path.read_bytes()
        else:
            require(path.is_dir(), "special file refused")
    return result


def safe_name(name):
    path = PurePosixPath(name)
    require(name and "\\" not in name and ":" not in name and not path.is_absolute()
            and all(p not in ("", ".", "..") for p in name.split("/")), "unsafe archive path: " + name)


def read_archive(path):
    result = {}
    with zipfile.ZipFile(path) as archive:
        require(len(archive.infolist()) <= 100, "too many archive members")
        total = 0
        for info in archive.infolist():
            safe_name(info.filename)
            require(info.filename not in result and info.filename.casefold() not in {x.casefold() for x in result}, "duplicate archive member")
            require(stat.S_IFMT(info.external_attr >> 16) == stat.S_IFREG, "non-regular archive member")
            require(info.file_size <= 1_048_576, "oversized member")
            total += info.file_size
            require(total <= 2_097_152, "oversized archive payload")
            result[info.filename] = archive.read(info)
    manifest_name = "swift-json/MANIFEST.json"
    require(manifest_name in result, "missing archive manifest")
    manifest = json.loads(result.pop(manifest_name))
    records = manifest["files"]
    require(len({r["path"] for r in records}) == len(records), "duplicate manifest record")
    require(set(result) == {r["path"] for r in records}, "manifest membership mismatch")
    for record in records:
        data = result[record["path"]]
        require(record["bytes"] == len(data) and record["sha256"] == sha(data), "manifest byte mismatch")
    return result


def check_identity(manifest, keys, label):
    require(set(manifest) <= keys, "unexpected " + label + " plugin component")
    require(manifest.get("name") == "swift-json" and manifest.get("version") == KIT_VERSION, label + " plugin identity mismatch")
    require(manifest.get("description") == DESCRIPTION, label + " plugin description mismatch")
    require(manifest.get("license") == "Apache-2.0" and manifest.get("repository") == REPOSITORY, label + " origin/license mismatch")


def validate_marketplace(repo):
    """Checks the repository marketplace that lists the in-repo plugin for Claude Code."""
    marketplace = json.loads((repo / MARKETPLACE).read_text())
    require(set(marketplace) <= {"$schema", "name", "owner", "metadata", "plugins"}, "unexpected marketplace field")
    require(marketplace["name"] == MARKETPLACE_NAME and marketplace["owner"].get("name"), "marketplace identity mismatch")
    plugins = marketplace["plugins"]
    require(len(plugins) == 1, "marketplace must list exactly the swift-json plugin")
    entry = plugins[0]
    require(set(entry) <= {"name", "source", "description", "version", "author", "homepage", "repository", "license",
                           "keywords", "category"}, "unexpected marketplace entry field (components belong in the plugin)")
    require(entry["name"] == "swift-json" and entry["source"] == "./plugins/swift-json", "marketplace entry source mismatch")
    require(entry.get("version") == KIT_VERSION and entry.get("description") == DESCRIPTION, "marketplace entry drift")
    return {"marketplace": marketplace["name"], "install": "swift-json@" + marketplace["name"]}


def git_blob(repo, commit, path):
    return subprocess.run(["git", "show", commit + ":" + path], cwd=repo, capture_output=True, check=True).stdout


def has_commit(repo):
    return subprocess.run(["git", "cat-file", "-e", STABLE + "^{commit}"], cwd=repo, capture_output=True).returncode == 0


def macro_records():
    return [{"id": recipe, "executable": MACRO_CONSUMER, "marker": "// RECIPE " + recipe,
             "sources": [{"path": path, "url": MACRO_REPOSITORY + "/blob/" + MACRO_STABLE + "/" + path, "sha256": digest}
                         for path, digest in sources.items()]}
            for recipe, sources in MACRO_RECIPES.items()]


def compatibility_document(skill, repo):
    """Builds the canonical map from the pinned commit's bytes and the local kit files."""
    tree = subprocess.check_output(["git", "rev-parse", STABLE + "^{tree}"], cwd=repo, text=True).strip()
    require(tree == TREE, "pinned commit tree mismatch")
    sf = files(skill)
    recipes = [{"id": recipe, "executable": CONSUMER, "marker": "// RECIPE " + recipe,
                "sources": [{"path": path, "url": REPOSITORY + "/blob/" + STABLE + "/" + path,
                             "sha256": sha(git_blob(repo, STABLE, path))} for path in paths]}
               for recipe, paths in RECIPES.items()]
    local = [{"path": p, "sha256": sha(sf[p]), "bytes": len(sf[p])}
             for p in sorted(SKILL_FILES - {"references/compatibility.json"})]
    return {
        "schema_version": 1,
        "kit_version": KIT_VERSION,
        "validated_library": {"version": LIBRARY_VERSION, "commit": STABLE, "tree": TREE,
                              "repository": REPOSITORY + ".git"},
        "validated_macros": {"version": MACRO_VERSION, "commit": MACRO_STABLE, "tree": MACRO_TREE,
                             "repository": MACRO_REPOSITORY + ".git", "products": MACRO_PRODUCT_ORDER},
        "baseline": {
            "swift_tools_compiler": "6.2+",
            "swift_language_mode": "6",
            "apple_deployment": "macOS 15+, iOS/iPadOS 18+, tvOS 18+, watchOS 11+, visionOS 2+ (compile-time evidence below 27)",
            "apple_development": "Xcode 27 / macOS 27 SDK",
            "linux": "separately qualified 64-bit Ubuntu 24.04/glibc",
            "wasi": "separately qualified full-language wasm32-unknown-wasip1 core scope",
        },
        "products": PRODUCT_ORDER,
        "cli": "swift-json",
        "later_versions_validated_by_this_kit": False,
        "recipes": recipes,
        "macro_recipes": macro_records(),
        "local_files": local,
        "authoring_sources": AUTHORING_SOURCES,
    }


def validate_plugin(root, schema=None):
    payload = files(root)
    require(set(payload) == PLUGIN_FILES, "unexpected/missing plugin files")
    manifest = json.loads(payload["plugin.json"])
    require(manifest["$schema"] == "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json", "schema mismatch")
    check_identity(manifest, PORTABLE_KEYS, "portable")
    claude = json.loads(payload[".claude-plugin/plugin.json"])
    check_identity(claude, CLAUDE_KEYS, "Claude Code")
    require({k: v for k, v in claude.items() if k != "homepage"} == {k: v for k, v in manifest.items() if k != "$schema"},
            "host manifests disagree")
    if schema:
        import jsonschema
        jsonschema.Draft202012Validator(json.loads(Path(schema).read_text())).validate(manifest)
    skill = root / "skills/swift-json"
    sf = files(skill)
    header = sf["SKILL.md"].decode().split("---", 2)
    require(len(header) == 3 and header[0] == "", "missing skill frontmatter")
    metadata = {}
    for line in header[1].strip().splitlines():
        key, value = line.split(":", 1)
        require(key not in metadata, "duplicate skill metadata")
        metadata[key] = json.loads(value.strip()) if value.strip().startswith('"') else value.strip()
    require(metadata.get("name") == "swift-json" and set(metadata) == {"name", "description"}, "skill identity mismatch")
    require("ThorFuchs/Swift-JSON" in metadata["description"] and "Foundation.JSONSerialization" in metadata["description"], "ambiguous discovery scope")
    require(len(metadata["description"]) <= 1024, "skill description too long for portable hosts")
    require(150 <= len(sf["SKILL.md"].splitlines()) <= 250, "entry point length outside intended range")
    for name, data in sf.items():
        text = data.decode()
        require(not any(p in text for p in ("/private/tmp/", "/Users/", "sk-proj-", "ghp_")), "private marker in " + name)
        if name.endswith(".md"):
            require("```swift" not in text.lower(), "untested duplicate Swift fence; use canonical asset source")
            for link in re.findall(r"\]\(([^\s)]+)\)", text):
                if re.match(r"https://", link):
                    continue
                require(not re.match(r"[a-zA-Z]+:", link), "unsupported link scheme")
                target = (skill / name).parent / link.split("#")[0]
                require(target.resolve().is_relative_to(skill.resolve()) and target.exists(), "broken/escaping internal link: " + link)
            require(LIBRARY_VERSION in text or name != "SKILL.md", "entry point does not name the validated library")
    compatibility = json.loads(sf["references/compatibility.json"])
    require(compatibility["kit_version"] == KIT_VERSION, "kit version mismatch")
    library = compatibility["validated_library"]
    require((library["version"], library["commit"], library["tree"]) == (LIBRARY_VERSION, STABLE, TREE), "stable authority mismatch")
    require(compatibility["products"] == PRODUCT_ORDER and len(PRODUCT_ORDER) == len(PRODUCTS), "stable product mismatch")
    require(compatibility["later_versions_validated_by_this_kit"] is False, "later-version boundary missing")
    records = compatibility["local_files"]
    require(len(records) == len({r["path"] for r in records}) and {r["path"] for r in records} == SKILL_FILES - {"references/compatibility.json"}, "local source map incomplete")
    for record in records:
        data = sf[record["path"]]
        require(record["bytes"] == len(data) and record["sha256"] == sha(data), "stale local source map: " + record["path"])
    recipes = compatibility["recipes"]
    require([r["id"] for r in recipes] == list(RECIPES), "recipe coverage mismatch")
    code = sf[CONSUMER].decode()
    require(set(re.findall(r"^import (\w+)$", code, re.M)) == PRODUCTS | {"Foundation"}, "consumer imports mismatch")
    require(set(re.findall(r'\.product\(name: "(\w+)"', sf["assets/consumer/Package.swift"].decode())) == PRODUCTS, "consumer products mismatch")
    require('exact: "' + LIBRARY_VERSION + '"' in sf["assets/consumer/Package.swift"].decode(), "consumer pin mismatch")
    require(re.findall(r"^// RECIPE ([a-z0-9-]+)$", code, re.M) == list(RECIPES), "unmapped recipe marker")
    require(tuple(re.findall(r'check\("([^"]+)"', code)) == CHECK_SITES and len(set(CHECK_IDS)) == len(CHECK_IDS), "recipe assertion identity drift")
    require("KIT_RECIPES passed recipes=%d libraries=%d" % (len(RECIPES), len(PRODUCTS)) in code, "consumer completion line mismatch")
    for recipe in recipes:
        require(recipe["marker"] == "// RECIPE " + recipe["id"] and recipe["marker"] in code, "missing executable recipe: " + recipe["id"])
        require([s["path"] for s in recipe["sources"]] == RECIPES[recipe["id"]], "recipe source list drift: " + recipe["id"])
        for source in recipe["sources"]:
            safe_name(source["path"])
            require(source["url"] == REPOSITORY + "/blob/" + STABLE + "/" + source["path"] and re.fullmatch(r"[0-9a-f]{64}", source["sha256"]), "mutable/unhashed recipe source")
    macros = compatibility["validated_macros"]
    require((macros["version"], macros["commit"], macros["tree"]) == (MACRO_VERSION, MACRO_STABLE, MACRO_TREE), "macro authority mismatch")
    require(compatibility["macro_recipes"] == macro_records(), "macro recipe source map drift")
    code = sf[MACRO_CONSUMER].decode()
    package = sf["assets/macros-consumer/Package.swift"].decode()
    require(set(re.findall(r"^import (\w+)$", code, re.M)) == set(MACRO_PRODUCT_ORDER), "macro consumer imports mismatch")
    require(re.findall(r'exact: "([^"]+)"', package) == [MACRO_VERSION, LIBRARY_VERSION], "macro consumer pin mismatch")
    require(re.findall(r"^// RECIPE ([a-z0-9-]+)$", code, re.M) == list(MACRO_RECIPES), "unmapped macro recipe marker")
    require(tuple(re.findall(r'check\("([^"]+)"', code)) == MACRO_CHECK_IDS, "macro assertion identity drift")
    require(MACRO_SUMMARY in code, "macro consumer completion line mismatch")
    return {"plugin_files": len(payload), "skill_files": len(sf), "recipes": len(recipes), "macro_recipes": len(MACRO_RECIPES),
            "schema_validation": "passed" if schema else "not_run: supply current local --schema with jsonschema installed"}


def verify_sources(root, repo):
    """Compares the committed map with one regenerated from the pinned commit's bytes."""
    if not has_commit(repo):
        return "not_run: pinned commit " + STABLE + " is not available locally"
    expected = compatibility_document(root / "skills/swift-json", repo)
    actual = json.loads((root / "skills/swift-json/references/compatibility.json").read_text())
    require(actual == expected, "compatibility map differs from the pinned commit; run --write-compatibility")
    return "passed: %d source bindings at %s" % (sum(len(r["sources"]) for r in expected["recipes"]), STABLE)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--plugin", type=Path)
    parser.add_argument("--schema", type=Path)
    parser.add_argument("--require-git", action="store_true", help="Refuse missing pinned commit evidence (kit release gate).")
    parser.add_argument("--plugin-zip", type=Path)
    parser.add_argument("--skill-zip", type=Path)
    parser.add_argument("--write-compatibility", action="store_true",
                        help="Regenerate references/compatibility.json from the pinned commit, then validate.")
    args = parser.parse_args()
    repo = Path(__file__).resolve().parent.parent
    root = args.plugin or repo / "plugins/swift-json"
    if args.write_compatibility:
        path = root / "skills/swift-json/references/compatibility.json"
        path.write_text(json.dumps(compatibility_document(root / "skills/swift-json", repo), indent=2) + "\n")
    result = validate_plugin(root, args.schema)
    result["recipe_sources"] = verify_sources(root, repo)
    if args.require_git:
        require(result["recipe_sources"].startswith("passed:"), "pinned commit required for kit acceptance")
    result.update(validate_marketplace(repo))
    if args.plugin_zip or args.skill_zip:
        require(args.plugin_zip and args.skill_zip, "both archives required")
        plugin = read_archive(args.plugin_zip)
        standalone = read_archive(args.skill_zip)
        expected_plugin = {"swift-json/" + p: b for p, b in files(root).items()}
        expected_skill = {"swift-json/" + p: b for p, b in files(root / "skills/swift-json").items()}
        require(plugin == expected_plugin and standalone == expected_skill, "archive differs from canonical source")
        result["canonical_distributions"] = "byte-identical skill payload"
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
