# ``JSONSchema``

Draft 2020-12 compilation, evaluation and declaration inspection over exact JSON.

Create a ``JSONSchemaDocument`` from an object or boolean. Supply external
resources explicitly through an immutable ``JSONSchemaRegistry``. The compiler
resolves RFC 3986 resource identities, Pointer/anchor fragments, vocabulary
requirements and static targets into an immutable ``CompiledJSONSchema``.
There is no runtime network resolver. Ambiguous identifiers and anchors fail.
Official packaged meta-schemas are pinned, integrity-checked and evaluated by a
staged bootstrap before caller schemas are accepted. Custom meta-schemas using
supported vocabularies can be supplied in the registry.

``JSONSchemaValidator`` evaluates through explicit invocation-owned frames.
Productive recursive references can revisit another instance location;
nonproductive active states throw ``JSONSchemaEvaluationFailure``. Operational
failures, cancellation and resource exhaustion are never invalidity verdicts.
Numeric assertions are exact. String length counts scalars. Evaluated property
and item locations flow only through the successful branches required by each
applicator, including `contains` and `unevaluated*`.

Format is an annotation by default. The format-assertion vocabulary or the
explicit `formatAssertion` option enables native recognizers. Unknown formats
in a required format-assertion vocabulary fail compilation; an unknown name in
explicit optional assertion mode remains an annotation. Internationalized
recognizers use fixed Unicode 13.0.0 nontransitional STD3 UTS46 mapping, NFC and
IDNA2008/contextual/bidi checks. Content keywords remain metadata and do not
automatically decode or parse instance content.

Only Draft 2020-12 is processed by default; another `$schema` fails compilation.
``JSONSchemaOptions/compatibility`` opts into behavior of earlier drafts:
``JSONSchemaCompatibility/legacyDependencies`` evaluates the Draft 7 `dependencies`
keyword, and ``JSONSchemaCompatibility/historicDialects`` processes resources that
declare Draft 7 or Draft 2019-09 under that draft's keywords. What this library would
read differently from such a draft (an array-form `items`, `$recursiveRef`) still fails
compilation.

The package-private regex VM targets ECMA-262 11th edition (2020), with fixed
case-sensitive Unicode u-equivalent behavior and unanchored scalar searches.
It supports classes/properties, captures/backreferences, counted/greedy/lazy
repetition and directional lookarounds. It has compilation, forward scanning,
state, capture, aggregate work and cancellation budgets. Identical programs
are shared by exact spelling within one plan; each search owns its state.
There is no Foundation regex fallback or public regex product.

## Results and declarations

``JSONValidationResult`` contains the verdict, structured issues, optional
annotations and a diagnostic completeness indicator. `output()` adapts the
recorded result to flag/basic Draft 2020-12 output JSON. A flag-only result
cannot be upgraded to invent basic errors. Complete output capacity failure
throws; best-effort diagnostics explicitly report incompleteness while semantic
work still completes. The legacy output enum remains flag/basic only.

For opt-in Detailed diagnostics, use
`JSONSchemaValidator.validateDetailed(_:against:)` or its report variant.
The immutable ``JSONDetailedValidationResult`` retains actual application
occurrences, reference targets, instance locations and relevant error or
annotation evidence. It does not expose a recursive public node model.
Call `output()` or `output(statistics:)` on that result to materialize exact
JSON with a separate bounded core operation. Complete payload-free unary
structural wrappers collapse; the root, local payloads, branching and
incomplete evidence remain. Successful output contains annotations only
if requested with `collectAnnotations`. A successful verdict may otherwise
have an empty annotation collection. Invalid output retains errors only.

```swift
import JSON
import JSONSchema

let diagnosticSchema = try JSONOperationReport.collecting { statistics in try JSONSchemaCompiler().compile(
    JSONParser().parse(#"{"properties":{"count":{"type":"number"}}}"#), statistics: &statistics) }.result
let diagnosticReport = try JSONOperationReport.collecting { statistics in try JSONSchemaValidator().validateDetailed(
    JSONParser().parse(#"{"count":"bad"}"#), against: diagnosticSchema, statistics: &statistics) }
let diagnosticOutput = try JSONOperationReport.collecting { statistics in try diagnosticReport.result.output(statistics: &statistics) }
let diagnosticBytes = try JSONWriter().write(diagnosticOutput.result)
precondition(!diagnosticReport.result.isValid && diagnosticReport.result.diagnosticsComplete)
precondition(diagnosticOutput.result.objectValue?["valid"] == .boolean(false))
precondition(diagnosticOutput.statistics[.outputBytes] == UInt64(diagnosticBytes.count))
```

The root `diagnosticsComplete` is a Swift-JSON extension to the minimum
Draft 2020-12 output shape. Best effort may omit diagnostic evidence, but
rendering always either returns a complete JSON value or throws. The
reported `outputBytes` measures default compact writing, not later
formatting. Verbose output remains outside the API.

``JSONSchemaNodeView`` exposes raw declarations and exact constraints, resource
identity and optional static/initial dynamic reference targets. Declarations
are not inferred effective schemas, do not insert defaults and cannot promise
final dynamic targets without an evaluation scope.

## Cumulative public work reports

The compiler's raw JSON `compile(_:retrievalURI:registry:statistics:)` overload includes document admission
and compilation in one meter. Its document overload begins after construction.
Use parser, compiler, validator and writer reports to carry a checked remaining
work allowance across separate public calls. WorkUnits includes subsystem work;
subtract it once and retain subsystem ceilings separately. A failed stage ends
the composed operation because successful reports cannot describe failed work.
Internal mutable meters remain private.

An ordinary invalid verdict is a completed evaluation, not a thrown operational failure. Detailed capture and output materialization have distinct finite reports. Preserve the plan, diagnostics completeness and explicit offline registry.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Guides

- <doc:OfflineValidation>
- <doc:InferringSchemas>
- <doc:ProviderSchemas>
- <doc:CompiledPlanConvenience>

### Documents and plans
- ``JSONSchemaDocument``
- ``JSONSchemaRegistry``
- ``JSONSchemaURI``
- ``JSONSchemaBuilder``
- ``JSONSchemaCompiler``
- ``CompiledJSONSchema``
- ``JSONSchemaCompilationFailure``

### Schemas from data
- ``JSONSchemaInference``
- ``JSONSchemaInferenceOptions``

### Evaluation and output
- ``JSONSchemaValidator``
- ``JSONSchemaOptions``
- ``JSONSchemaCompatibility``
- ``JSONValidationResult``
- ``JSONDetailedValidationResult``
- ``JSONValidationIssue``
- ``JSONValidationOutput``
- ``JSONSchemaEvaluationFailure``

### Declaration inspection
- ``JSONSchemaNodeView``
- ``JSONDeclaredAnnotations``
- ``JSONSchemaReferenceTarget``

### Provider request fragments
- ``JSONProviderSchema``
- ``JSONSchemaProviderProfile``
- ``JSONSchemaProviderLimits``
- ``JSONSchemaProviderCompatibility``
- ``JSONSchemaProviderIssue``
- ``JSONSchemaProviderIssueCode``
- ``JSONSchemaProviderMetric``
- ``JSONSchemaProviderFailure``
- ``JSONStrictSchema``
- ``JSONStrictSchemaFailure``
