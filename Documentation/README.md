# Swift-JSON documentation

Latest published stable: [1.12.1 — Consumer integration and diagnostic hardening](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1).
Thirteen libraries plus CLI, fourteen catalogs, macOS 15 / iOS 18 deployment minima,
Swift 6.2+ (qualified on 6.4). See the [release notes](ReleaseNotes/1.12.1.md),
[publication record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.1Publication.md), and
[source-line matrix](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/ReleaseLines.md). The site documents the latest stable release;
matching release assets provide the frozen reference.

Start with the [Developer guide](DeveloperGuide/README.md) for task selection,
standalone examples and operation boundaries, then the [package README](../README.md) for installation, product selection
and executable examples. This index links the behavioral contracts and qualification.
For exact 1.12.1 source, see the [published release](https://github.com/ThorFuchs/Swift-JSON/releases/tag/1.12.1) and the [qualification record](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.1Publication.md).

Published 1.12.0 introduced [typed locations and structured diagnostics](DeveloperGuide/LocationsAndDiagnostics.md) and [complete operations](DeveloperGuide/CompleteOperations.md). These APIs are absent from 1.11.0. See the [1.12.0 notes](ReleaseNotes/1.12.0.md) and [historical integration qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/Release1.12.md).

## API references and guided reading

Release 1.12.1 contains fourteen DocC catalogs: thirteen product references and the shared non-product JSONDSLCore reference:

| Product | Catalog source | Guide |
| --- | --- | --- |
| JSON | [JSON](../Sources/JSON/Documentation.docc/JSON.md) | [Exact values and native coding](../Sources/JSON/Documentation.docc/ExactValuesAndCoding.md) |
| JSONSchema | [JSONSchema](../Sources/JSONSchema/Documentation.docc/JSONSchema.md) | [Offline schema validation](../Sources/JSONSchema/Documentation.docc/OfflineValidation.md) |
| JSONSchemaExamples | [JSONSchemaExamples](../Sources/JSONSchemaExamples/Documentation.docc/JSONSchemaExamples.md) | [Verified candidates](../Sources/JSONSchemaExamples/Documentation.docc/VerifiedCandidates.md) |
| JSONBridges | [JSONBridges](../Sources/JSONBridges/Documentation.docc/JSONBridges.md) | [Foundation interop](../Sources/JSONBridges/Documentation.docc/FoundationInterop.md) |
| JSONStreaming | [JSONStreaming](../Sources/JSONStreaming/Documentation.docc/JSONStreaming.md) | [Completion and backpressure](../Sources/JSONStreaming/Documentation.docc/CompletionAndBackpressure.md) |
| JSONRendering | [JSONRendering](../Sources/JSONRendering/Documentation.docc/JSONRendering.md) | [Formatted rendering](../Sources/JSONRendering/Documentation.docc/FormattedRendering.md) |
| JSONInspection | [JSONInspection](../Sources/JSONInspection/Documentation.docc/Navigation.md) | [Exact traversal](../Sources/JSONInspection/Documentation.docc/Traversal.md) |
| JSONPath | [JSONPath](../Sources/JSONPath/Documentation.docc/JSONPath.md) | [Bounded queries](../Sources/JSONPath/Documentation.docc/BoundedQueries.md) |
| JSONPatch | [JSONPatch](../Sources/JSONPatch/Documentation.docc/JSONPatch.md) | [Choosing and applying patches](../Sources/JSONPatch/Documentation.docc/ApplyingPatches.md) |
| JSONInspection | [JSONInspection](../Sources/JSONInspection/Documentation.docc/JSONInspection.md) | [Bounded workflows](../Sources/JSONInspection/Documentation.docc/BoundedWorkflows.md) |
| JSONTransform | [JSONTransform](../Sources/JSONTransform/Documentation.docc/JSONTransform.md) | [Indexed selection](../Sources/JSONTransform/Documentation.docc/IndexedSelection.md) |
| JSONValueDSL | [JSONValueDSL](../Sources/JSONValueDSL/Documentation.docc/JSONValueDSL.md) | [Authored values](../Sources/JSONValueDSL/Documentation.docc/AuthoredValues.md) |
| JSONSchemaDSL | [JSONSchemaDSL](../Sources/JSONSchemaDSL/Documentation.docc/JSONSchemaDSL.md) | [Authored schemas](../Sources/JSONSchemaDSL/Documentation.docc/AuthoredSchemas.md) |
| JSONDSLCore (shared) | [JSONDSLCore](../Sources/JSONDSLCore/Documentation.docc/JSONDSLCore.md) | Shared generic structure; no standalone product |

[Browse the public documentation](https://thorfuchs.github.io/Swift-JSON/) or
[build and view the DocC catalogs locally](DocumentationTooling.md). The site
documents the latest stable release and publishes only after the complete required Native CI matrix passes.
Compiled archives and public symbol graphs remain available in CI artifacts.

The [CLI guide](CLI.md) covers executable workflows and release/source metadata.
Online references describe the latest stable release; tagged releases include matching compiled catalogues.

## Behavioral contracts

- [Process decisions (ADRs)](Decisions/0001-lean-process.md)
- [Swift 6.2 toolchain floor (ADR 0010)](Decisions/0010-swift-6.2-floor.md)
- [Actual public API and ownership](Architecture/API.md)
- [Exact numbers, conversion and scalar identity](Architecture/NumbersAndUnicode.md)
- [Finite resource accounting](Architecture/ResourceLimits.md), [49 metric policies](Architecture/ResourceProfiles.json) and [cap ownership](Qualification/LimitsMatrix.json)
- [Draft 2020-12, regex dialect and declaration inspection](Architecture/SchemaAndRegex.md)
- [Strict streaming and certified completion](Architecture/Streaming.md)
- [Pointer, JSON Patch and Merge Patch](Architecture/Patch.md)
- [Concurrency, cancellation and caller-work boundaries](Architecture/Concurrency.md)
- [Linux platform and portable schema integrity](Architecture/Linux.md)
- [Current WASI scope](Architecture/WebAssembly.md) and [historical WASI audit](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/WebAssemblyAudit.md)

- [CLI implementation history](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Plan.md) and [foundation contract](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Foundation.md)

## Consumers, qualification and maintenance

- [Compiled external public consumer](../Examples/Consumer/README.md)
- [Schema example public API](Architecture/Release1.6/API.md), [resource scope](Architecture/Release1.6/SchemaExamplesLimits.md) and [runnable guide examples](../Examples/SchemaExamplesConsumer/README.md)
- [Published Navigation and historical N0/N1 source authority](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/SOURCE-AUTHORITY.md), [original traversal decisions](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/API-DECISIONS.md) and [N1 promotion history](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/N1Promotion.md). JSONInspection is released in 1.6.0; the original N0/N1 stage gates remain dated history.
- [Inspection history](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/StructuralIntelligence/Inspection.md) records the earlier N2 stage; Inspection, Transform and the authored DSLs shipped in 1.7.0. Historical admission records retain their original scope.

- [Downstream JSON/JSONSchema interface](ConsumerInterface.md) and [runnable public consumer](../Tools/MCPReadiness/README.md)
- [Independent-suite policies and qualification](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/README.md)
- [Native CI lanes and receipts](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/CI/README.md)
- [Release performance and reviewed streaming comparison](Performance/README.md)
- [Development scripts](../Scripts/README.md)
- [Contribution workflow](../CONTRIBUTING.md), [security reporting](../SECURITY.md) and [support](../SUPPORT.md)
- [Release preparation](../RELEASING.md) and [changelog](../CHANGELOG.md)

## Provenance and licenses

Original code is Apache-2.0. See the [license](../LICENSE), [notice](../NOTICE),
[third-party notices](../THIRD_PARTY_NOTICES.md), [license directory](../Licenses),
[adaptation manifest](Architecture/ExtractionManifest.json) and
[pinned inputs](Architecture/UpstreamPins.json). Qualification inputs are separate
from the empty library dependency graph.

- [Offline provider schemas and request fragments](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/Release1.4/Providers.md), [frozen profile tables](Architecture/Release1.4/ProviderProfiles.json) and the [DocC guide](../Sources/JSONSchema/Documentation.docc/ProviderSchemas.md).

The released Inspection and Transform catalogs link current guides. The earlier
1.6.1 maintenance line lacks these products; source-bound receipts define each
release's tested scope.

## Optional authored DSLs (historical design and current guides)

- [Integration plan and source boundary](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/DualDSL/Plan.md)
- [Resource, naming and compiler decisions](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Architecture/DualDSL/Decisions.md)
- [Real-engine acceptance mapping](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/Documentation/Qualification/DualDSL/README.md)
- [Typed value guide](../Sources/JSONValueDSL/Documentation.docc/AuthoredValues.md)
- [Typed schema guide](../Sources/JSONSchemaDSL/Documentation.docc/AuthoredSchemas.md)

- [Complete operations and explicit policies (1.12 candidate)](DeveloperGuide/CompleteOperations.md)
