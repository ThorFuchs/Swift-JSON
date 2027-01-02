#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Execute public native CI lanes with command, source and environment receipts."""
import argparse, datetime, hashlib, json, os, pathlib, re, subprocess, sys
from archive_candidate import files
from generate_cli_identity import GENERATED as CLI_IDENTITY, rendered as cli_identity
from qualify_native_reproduction import CONSUMER_COMMANDS, validate_consumer_reproduction
from tarfile import TarError
from preflight import collect, collect_linux
from testing_events import read_events
from test_inventory import inventory, platform_counts
from p2_acceptance import check_borrow_receipt, check_private_receipt, check_exact_receipt
from graph_acceptance import check_graph_receipt, check_public_graph_receipt
from store_acceptance import check_store_vectors, check_store_consumer
from qualify_structural_workflows import check_receipt as check_workflow_consumer
from qualify_structural_acceptance import check_receipt as check_structural_acceptance
from projection_acceptance import check_public_projection_receipt

ROOT = pathlib.Path(__file__).resolve().parents[1]
ARCHIVE_COMMAND_TIMEOUT_SECONDS = 5200
# Lanes run by .github/workflows (see Scripts/native_lanes.py), the archive
# child lane, and the manual WASI lane.
LANES = ['source-preflight', 'apple', 'native', 'safety', 'docs', 'composition', 'platform-floor',
         'archive', 'archive-pr', 'archive-consumer', 'linux', 'linux-safety', 'wasm']
# The WASI test runners exclude the CLI target (see Documentation/Architecture/WebAssembly.md).
WASI_EXCLUDED = ('JSONCLITests',)
SHARED_TESTS = 'independentCodecFacadesAndExactValuesCanBeSharedAcrossTasks|concurrentSchemaEvaluationsHaveExclusiveDynamicRegexAndAnnotationState|sharedRegexProgramHasExclusiveConcurrentSearchState|immutableIndexedObjectCanBeSharedAcrossTasks|qaSharedPayloadAndRootHaveIndependentConcurrentReadScopes|sha256InputCapacityAndConcurrentInvocationsRemainIndependent|sharedFormattedHTMLRendererHasIndependentConcurrentInvocations|sharedAnnotatedDocumentRendererHasIndependentConcurrentInvocations|sharedExportPreparationsHaveIndependentConcurrentState|applePDFSimultaneousJobsHaveIndependentStateAndCancellation|sharedFilterPlanHasIndependentConcurrentInvocations|structuredSharedRendererPlansHaveInvocationOwnedState|sharedProviderBridgeHasIndependentConcurrentInvocations|e2SharedBridgeInputsHaveInvocationOwnedState|e2SharedCompiledPlanFacadeHasIndependentInvocationState'
SHARED_TESTS += '|compositionIndependentScopesCanBeSharedAcrossTasks'
SHARED_TESTS += '|qaStreaming|qaE2E(SharedPlan|RootImport|NDJSONImport|AwaitedSink|ExactWorkflow)'
SHARED_TESTS += '|g1SharedPreparedGeneratorHasIndependentConcurrentInvocations|g3SharedTypedGeneratorHasIndependentConcurrentInvocations|g4SharedAdvancedGeneratorHasIndependentConcurrentInvocations|g5SharedPreparationSeparatesConcurrentFailureAndSuccessHealth'
SHARED_TESTS += '|navigationSharedImmutableRootIndependentInvocations|navigationPreparedD0IndependentConcurrentHealth'
SHARED_TESTS += '|inspectionI17CoverageSpansReplacementAndSharedInvocations'
SHARED_TESTS += '|snapshotS19NavigationParityAndIndependentInvocations|snapshotV22ConcurrentLookupsUseIndependentAdmissionAndHealth'
SHARED_TESTS += '|jtxPlanIsSendableAndExecutionsHaveIndependentHealth'
SHARED_TESTS += '|projectionP16SharedViewsHaveIndependentHealthAndLegacyStatistics'
SHARED_TESTS += '|exactProjectionPUB07SharedPublicViewsKeepIndependentHealth'
SHARED_TESTS += '|p2SetSSET18SharedImmutableViewsHaveIndependentLedgers|p2MatrixMAT18SharedTransposesHaveIndependentReads'
SHARED_TESTS += '|graphG30ConcurrentViewsHaveIndependentHealth|graphGP14ConcurrentQueries'
SHARED_TESTS += '|dslSharedFinalizationAndPlansAreInvocationOwned'
SHARED_TESTS += '|storeR06TerminalQuotasNeverPublishAndImmutableConcurrentHealth'
SHARED_TESTS += '|selectionSharedImmutablePlanHasIndependentPopulationAndFailureHealth'
SHARED_TESTS += '|bindingSharedDefinitionAndCompilationHaveIndependentHealth|bindingSharedSelectionSpikeReusesOnePlanIndependently'
SHARED_TESTS += '|workflowSharedImmutablePlansHaveIndependentBatchAndStoreHealth'
SHARED_TESTS += '|acceptance18SharedPlansKeepIndependentCrossProductHealth'
SHARED_TESTS += '|dxbShared|dxcShared|dxWaveShared'
SHARED_TESTS += '|pathCancelledAndConcurrentPlanReuse|pathFilterPlanHasIndependentConcurrentInvocations|nestedFilterCancellationAndConcurrentReuseAreIndependent|regexCancellationAndIndependentConcurrentPlans|pathActiveNestedEvaluationCancellationCannotPublish|pathPublicFacadeCancellationAndIndependentReuse|d01DetailedLeafCancellationAndConcurrentReuse|d02DetailedSharedPlanAndResultHaveIndependentInvocations|d02DetailedActiveMaterializationCancellationIsTerminalAndResultReusable'

def release_build():
    """Tags, release branches and dispatched full qualification are release candidates."""
    ref = os.environ.get('GITHUB_REF', '')
    return (ref.startswith('refs/tags/') or ref.startswith('refs/heads/release/')
            or os.environ.get('GITHUB_EVENT_NAME') == 'workflow_dispatch'
            or os.environ.get('SWIFT_JSON_RELEASE_CANDIDATE') == '1')

def refresh_cli_identity():
    """Brings the generated CLI source identity up to date before inputs are recorded.

    The committed CLIBuildIdentity.swift is only kept current in release commits, so
    that pull requests do not conflict on it. Between releases every lane regenerates
    it here; release candidates must already carry the current value."""
    path = ROOT / CLI_IDENTITY
    expected = cli_identity()
    if path.is_file() and path.read_text() == expected:
        return 'current'
    if release_build():
        print('CLI_IDENTITY failed stale committed source identity on a release candidate; '
              'run python3 -B Scripts/generate_cli_identity.py and commit the result', file=sys.stderr)
        sys.exit(1)
    path.write_text(expected)
    return 'regenerated'

def snapshot():
    return [{'path': p.relative_to(ROOT).as_posix(), 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()} for p in files()]

def commands(lane, output):
    # The qualification executable resolves output paths from its repository root.
    output = output.relative_to(ROOT)
    if lane == 'source-preflight':
        return [
            ['python3', '-B', 'Scripts/public_check.py'],
            ['python3', '-B', 'Scripts/generate_cli_identity.py', '--check'],
            ['python3', '-B', 'Scripts/generate_builtin_metaschemas.py', '--check'],
            ['python3', '-B', 'Scripts/test_qualification_harness.py'],
            ['python3', '-B', 'Scripts/verify_testing_events.py'],
            ['python3', '-B', 'Scripts/verify_html_assets.py'],
        ]
    if lane == 'composition':
        result = [
            ['swift', 'test', '--filter', 'composition|composed|caughtOperationalFailureCannotComplete'],
            ['swift', 'test', '-c', 'release', '--filter', 'composition|composed|caughtOperationalFailureCannotComplete'],
            ['swift', 'run', '--package-path', 'Tools/CompositionQualification', 'CompositionConsumer'],
            ['swift', 'run', '-c', 'release', '--package-path', 'Tools/CompositionQualification', 'CompositionConsumer'],
            ['swift', 'test', '--package-path', 'Tools/CompositionQualification'],
            ['swift', 'test', '-c', 'release', '--package-path', 'Tools/CompositionQualification'],
            ['swift', 'test', '-c', 'release', '--sanitize', 'address', '--scratch-path', '.build/composition-address', '--package-path', 'Tools/CompositionQualification'],
            ['python3', '-B', 'Scripts/qualify_composition_scale.py', '--output', str(output / 'scale')],
            ['python3', '-B', 'Scripts/qualify_composition.py', '--output', str(output / 'compiler-negative')],
        ]
        return [c + ['--disable-xctest'] if sys.platform == 'linux' and c[:2] == ['swift', 'test'] else c for c in result]
    if lane == 'archive-consumer':
        return [list(command) for command in CONSUMER_COMMANDS]
    if lane in ('archive', 'archive-pr'):
        command = ['python3', '-B', 'Scripts/qualify_native_reproduction.py', '--output', str(output / 'reproduction')]
        if lane == 'archive-pr':
            command += ['--scope', 'consumer']
        return [['python3', '-B', 'Scripts/public_check.py'],
                ['python3', '-B', 'Scripts/test_native_reproduction_timeout.py'], command]
    if lane == 'wasm':
        # Manual lane: needs the pinned Swift WASI SDK, WasmKit and Node.
        return [
            ['python3', '-B', 'Scripts/public_check.py'],
            ['python3', '-B', 'Scripts/wasm_support.py', '--output', str(output / 'probes')],
        ]
    if lane == 'linux':
        # Root behavior/corpora remain required. SwiftData and Apple SDK/lifetime
        # probes are separate Apple acceptance; they never become Linux passes.
        return [c for c in commands('native', ROOT / output)
                if not any(x in c for x in ['Tools/MobileQualification', 'Scripts/qualify_release_1_1.py', 'Scripts/qualify_cli_ownership.py'])] + [
            ['python3', '-B', 'Scripts/qualify_linux_reproduction.py', '--output', str(output / 'reproduction')]]
    if lane == 'linux-safety':
        # Every behavior case uses Swift Testing. Do not start the generated
        # zero-case XCTest runners, which leak in the pinned Linux runtime.
        return [['python3', '-B', 'Scripts/linux_runtime_diagnostics.py', '--output', str(output / 'runtime-diagnostics')]] + [
            c + ['--disable-xctest'] if c[:2] == ['swift', 'test'] else c
            for c in commands('safety', ROOT / output)]
    if lane == 'platform-floor':
        return [['python3', '-B', 'Scripts/qualify_platform_floor.py', '--output', str(output / 'platform-floor')]]
    if lane == 'apple':
        # Per-PR macOS lane: Apple toolchain manifest, build and root tests plus the
        # Apple-only probes the Linux lanes exclude. Linux runs every portable
        # qualification consumer on both architectures; the complete native lane
        # still runs on main, release branches and dispatch.
        native = commands('native', ROOT / output)
        apple_only = ('Tools/MobileQualification', 'Scripts/qualify_release_1_1.py', 'Scripts/qualify_cli_ownership.py')
        return [c for c in native if c[:2] == ['swift', 'package'] or c[:2] == ['swift', 'test'] and '--package-path' not in c
                or c == ['swift', 'build', '-c', 'release'] or any(x in c for x in apple_only)]
    if lane == 'native':
        return [
            ['python3', '-B', 'Scripts/public_check.py'],
            ['python3', '-B', 'Scripts/generate_cli_identity.py', '--check'],
            ['python3', '-B', 'Scripts/generate_builtin_metaschemas.py', '--check'],
            ['python3', '-B', 'Scripts/test_qualification_harness.py'],
            ['swift', 'package', 'dump-package'],
            ['swift', 'package', 'show-dependencies', '--format', 'json'],
            ['swift', 'build', '-c', 'release'],
            ['python3', '-B', 'Scripts/verify_testing_events.py'],
            ['swift', 'test'], ['swift', 'test', '-c', 'release'],
            ['python3', '-B', 'Scripts/qualify_jsonpath_public.py', '--output', str(output / 'jsonpath-public')],
            ['python3', '-B', 'Scripts/qualify_cli.py', '--binary', '.build/release/swift-json', '--output', str(output / 'subprocess.json')], ['python3', '-B', 'Scripts/qualify_jsonpath_cli.py', '--binary', '.build/release/swift-json', '--output', str(output / 'jsonpath-cli')],
            ['python3', '-B', 'Scripts/qualify_cli_integration.py', '--binary', '.build/release/swift-json', '--output', str(output / 'integration-subprocess.json')], ['python3', '-B', 'Scripts/qualify_cli_limits.py', '--binary', '.build/release/swift-json', '--output', str(output / 'cli-limits.json')],
            ['python3', '-B', 'Scripts/qualify_cli_workflows.py', '--binary', '.build/release/swift-json', '--output', str(output / 'cli-workflows.json')],
            ['swift', 'build', '-c', 'release', '--package-path', 'Tools/CLIQualification', '--product', 'CLIExactCompare'],
            ['python3', '-B', 'Scripts/qualify_cli_cases.py', '--binary', '.build/release/swift-json', '--comparator', 'Tools/CLIQualification/.build/release/CLIExactCompare', '--gate', 'C1', '--output', str(output / 'foundation-vectors.json')], ['python3', '-B', 'Scripts/qualify_cli_cases.py', '--binary', '.build/release/swift-json', '--comparator', 'Tools/CLIQualification/.build/release/CLIExactCompare', '--gate', 'C2', '--output', str(output / 'vectors.json')],
            ['python3', '-B', 'Scripts/qualify_cli_cases.py', '--binary', '.build/release/swift-json', '--comparator', 'Tools/CLIQualification/.build/release/CLIExactCompare', '--gate', 'C3', '--output', str(output / 'arithmetic-vectors.json')],
            ['python3', '-B', 'Scripts/qualify_cli_cases.py', '--binary', '.build/release/swift-json', '--comparator', 'Tools/CLIQualification/.build/release/CLIExactCompare', '--gate', 'C4', '--output', str(output / 'advanced-vectors.json')],
            ['python3', '-B', 'Scripts/qualify_cli_cases.py', '--binary', '.build/release/swift-json', '--comparator', 'Tools/CLIQualification/.build/release/CLIExactCompare', '--gate', 'C5', '--output', str(output / 'integration-vectors.json')],
            ['swift', 'run', '-c', 'release', '--package-path', 'Tools/CLIQualification', 'ProviderConsumer'],
            ['python3', '-B', 'Scripts/qualify_schema_providers.py', '--binary', '.build/release/swift-json', '--output', str(output / 'providers.json')],
            ['python3', '-B', 'Scripts/qualify_cli_ownership.py', '--output', str(output / 'cli-ownership')],
            ['python3', '-B', 'Scripts/test_transform_ownership.py'],
            ['python3', '-B', 'Scripts/qualify_transform_ownership.py', '--output', str(output / 'transform-ownership')],
            ['python3', '-B', 'Scripts/qualify_transform.py', '--output', str(output / 'transform-consumer')],
            ['python3', '-B', 'Scripts/qualify_transform_bindings.py', '--output', str(output / 'transform-binding-consumer')],
            ['python3', '-B', 'Scripts/qualify_transform_selection.py', '--output', str(output / 'transform-selection-consumer')],
            ['python3', '-B', 'Scripts/qualify_release_1_1.py', '--mode', 'ownership', '--output', str(output / 'ownership.json')],
            ['python3', '-B', 'Scripts/qualify_release_1_1.py', '--mode', 'reader', '--output', str(output / 'reader.json')],
            ['swift', 'run', '-c', 'release', '--package-path', 'Examples/Consumer', 'Consumer'],
            ['python3', '-B', 'Scripts/qualify_schema_examples.py', '--output', str(output / 'schema-examples'), '--scratch-path', '.build'],
            ['python3', '-B', 'Scripts/qualify_schema_example_ownership.py', '--output', str(output / 'schema-example-ownership')],
            ['python3', '-B', 'Scripts/qualify_schema_example_generation.py', '--output', str(output / 'schema-example-generation')],
            ['python3', '-B', 'Scripts/qualify_schema_example_advanced.py', '--output', str(output / 'schema-example-advanced')],
            ['python3', '-B', 'Scripts/qualify_schema_example_matrix.py', '--output', str(output / 'schema-example-matrix')],
            ['python3', '-B', 'Scripts/qualify_distribution.py', '--output', str(output / 'distribution')],
            ['python3', '-B', 'Scripts/qualify_ergonomics.py'],
            ['python3', '-B', 'Scripts/qualify_dual_dsl.py', '--mode', 'imports', '--output', str(output / 'dsl-imports')],
            ['swift', 'run', '--package-path', 'Examples/DualDSL', 'DualDSLConsumer'],
            ['swift', 'run', '-c', 'release', '--package-path', 'Examples/DualDSL', 'DualDSLConsumer'],
            ['python3', '-B', 'Scripts/qualify_navigation.py', '--output', str(output / 'navigation')],
            ['python3', '-B', 'Scripts/qualify_inspection.py', '--output', str(output / 'inspection-consumer')],
            ['python3', '-B', 'Scripts/qualify_snapshot.py', '--output', str(output / 'snapshot-consumer')],
            ['python3', '-B', 'Scripts/qualify_projections.py', '--output', str(output / 'projection-codegen')],
            ['python3', '-B', 'Scripts/verify_p2_fixtures.py'],
            ['python3', '-B', 'Scripts/qualify_p2_borrowing.py', '--output', str(output / 'p2-borrowing')],
            ['python3', '-B', 'Scripts/qualify_p2.py', '--output', str(output / 'p2-isolation')],
            ['python3', '-B', 'Scripts/qualify_exact_projections.py', '--output', str(output / 'exact-projection-consumer')],
            ['python3', '-B', 'Scripts/qualify_public_projections.py', '--output', str(output / 'public-projection-consumer')],
            ['python3', '-B', 'Scripts/qualify_navigation_reducer.py', '--output', str(output / 'owned-codegen')],
            ['python3', '-B', 'Scripts/qualify_graph_context.py', '--output', str(output / 'graph-context')],
            ['python3', '-B', 'Scripts/qualify_graph.py', '--output', str(output / 'graph-compiler')],
            ['python3', '-B', 'Scripts/qualify_public_graph.py', '--output', str(output / 'public-graph-consumer')],
            ['python3', '-B', 'Scripts/qualify_store_preparation.py', '--output', str(output / 'prepared-codegen')],
            ['python3', '-B', 'Scripts/qualify_store.py', '--output', str(output / 'private-store-consumer')],
            ['python3', '-B', 'Scripts/qualify_structural_workflows.py', '--output', str(output / 'public-workflow-consumer')],
            ['python3', '-B', 'Scripts/qualify_structural_acceptance.py', '--output', str(output / 'structural-acceptance')],
            ['swift', 'test', '--package-path', 'Tools/MobileQualification'],
            ['swift', 'run', '-c', 'release', '--package-path', 'Tools/MobileQualification', 'MobileQualification'],
            ['swift', 'test', '--package-path', 'Tools/MCPReadiness'],
            ['swift', 'run', '-c', 'release', '--package-path', 'Tools/MCPReadiness', 'MCPReadiness', str(output / 'consumer.json')],
            ['swift', 'test', '--package-path', 'Tools/Qualification'],
            ['python3', '-B', 'Scripts/qualification_watchdog.py', '--timeout', '900', '--output', str(output / 'watchdog.json'), '--', 'swift', 'run', '-c', 'release', '--package-path', 'Tools/Qualification', 'Qualification', '--all', '--registry', 'Documentation/Qualification/FixtureRegistry.json', '--output', str(output / 'qualification.json')],
        ]
    if lane == 'safety':
        return [
            ['swift', 'test', '-c', 'release', '--sanitize', 'address', '--scratch-path', '.build/ci-address'],
            ['swift', 'test', '-c', 'release', '--sanitize', 'thread', '--scratch-path', '.build/ci-thread', '--filter', SHARED_TESTS],
            ['swift', 'build', '--scratch-path', '.build/ci-strict', '-Xswiftc', '-strict-memory-safety', '-Xswiftc', '-warnings-as-errors'],
            ['python3', '-B', 'Scripts/qualify_schema_example_lifetime.py', '--output', str(output / 'corpus-lifetime')],
        ]
    return [['python3', '-B', 'Scripts/qualify_exact_projections.py', '--output', str(output / 'exact-projection-consumer')],
            ['python3', '-B', 'Tools/DeveloperKitAcceptance/test_kit.py'],
            ['python3', '-B', 'Scripts/validate_developer_kit.py'],
            ['python3', '-B', 'Scripts/build_documentation.py']]

def materialized_outcomes(output):
    qualification = json.loads((output / 'qualification.json').read_text())
    consumer = json.loads((output / 'consumer.json').read_text())
    watchdog = json.loads((output / 'watchdog.json').read_text())
    if qualification['status'] != 'passed' or qualification['errors'] or watchdog['status'] != 'passed' or watchdog['exit_code'] != 0:
        raise ValueError('Independent qualification receipt failed')
    expected = {'nst/JSONTestSuite': (318, 287, 31), 'json-schema-org/JSON-Schema-Test-Suite': (2337, 2300, 37)}
    suites = qualification['suites']
    if {s['repository'] for s in suites} != set(expected) or len(suites) != 2:
        raise ValueError('Missing independent suite receipt')
    for suite in suites:
        if (suite['observed_cases'], suite['passed_cases'], suite['policy_cases']) != expected[suite['repository']] or suite['failed_cases'] or suite['unexpected_skips'] or len(suite['cases']) != suite['observed_cases']:
            raise ValueError('Missing, changed or failing independent case outcomes')
    authored = {a['name']: a for a in qualification['authored']}
    for name, count in [('authored_public_semantics', 82), ('public_budget_and_counter_boundaries', 9), ('deterministic_malformed_utf8_replay', 4396)]:
        if authored[name]['observed'] != count or authored[name]['failed']:
            raise ValueError('Missing or failing authored qualification')
    if consumer['status'] != 'passed' or (consumer['positiveCases'], consumer['negativeCases'], consumer['operationalErrors']) != (8, 12, 2) or len(consumer['outcomes']) != 20 or any(c['actual'] != c['expected'] for c in consumer['outcomes']):
        raise ValueError('Missing or failing rooted consumer outcomes')
    return {name: {'sha256': hashlib.sha256((output / name).read_bytes()).hexdigest()} for name in ['qualification.json', 'consumer.json', 'watchdog.json']}

def check_swift_tests(command, events, log):
    """Compare a `swift test` event stream with the functions in the test sources.

    An unfiltered run must execute exactly the source inventory for this host.
    A filtered run must execute every function whose identity matches the
    filter, nothing outside the inventory, and at least one function for each
    alternative of the filter, so a renamed test cannot drop out silently.
    """
    if events is None:
        return False
    package = command[command.index('--package-path') + 1] if '--package-path' in command else None
    expected = inventory(root=ROOT / package if package else ROOT)
    executed = set(events['function_names'])
    if '--filter' in command:
        pattern = command[command.index('--filter') + 1]
        required = {name for name in expected if re.search(pattern, name)}
        alternatives = pattern.split('|') if '(' not in pattern else [pattern]
        if not required or not required <= executed <= set(expected):
            return False
        if any(not any(re.search(a, name) for name in executed) for a in alternatives):
            return False
    elif executed != set(expected):
        return False
    parameterized = {name.split('.', 1)[1] for name in executed if expected[name]}
    if set(events['parameterized_functions']) != parameterized:
        return False
    if package is None and '--filter' not in command and not check_store_vectors(log):
        return False
    if package == 'Tools/Qualification':
        probes = re.findall(r'^CAP_PROBE (\w+) (\S+)$', log, re.MULTILINE)
        matrix = json.loads((ROOT / 'Documentation/Qualification/LimitsMatrix.json').read_text())
        expected_probes = {m['metric']: m['public_probe_outcome'] for m in matrix['metrics']}
        if len(probes) != len(expected_probes) or dict(probes) != expected_probes:
            return False
    return True

def check_result(command, code, log, events=None):
    passed = code == 0
    counts = events['bundle_counts'] if events is not None else []
    if command[:2] == ['swift', 'test']:
        passed = passed and check_swift_tests(command, events, log)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_cli.py'] and passed:
        data = json.loads(log.strip().splitlines()[-1])
        passed = data['observed'] == data['passed'] == 91 and data['failed'] == 0
    if command[:3] == ['python3', '-B', 'Scripts/qualify_composition_scale.py'] and passed:
        data = json.loads(log.strip().splitlines()[-1])
        passed = data['status'] == 'passed' and (data['cells'], data['completed_imports'], data['operational_refusals']) == (8, 5, 3) and data['adoption_status'] == 'bounded_fixtures_only' and data['simple_strategy_capacity_status'] == 'blocked' and data['unmet_capacity_targets'] == ['balanced-128-128']
    if command[:3] == ['python3', '-B', 'Scripts/qualify_cli_integration.py'] and passed:
        d = json.loads(log.strip().splitlines()[-1])
        passed = d['status'] == 'passed' and (d['observed'], d['passed'], d['failed']) == (35, 35, 0)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_cli_limits.py'] and passed:
        data = json.loads(log.strip().splitlines()[-1])
        passed = data['observed'] == data['passed'] == 33 and data['failed'] == 0 and data['metrics'] == 16
    if command[:3] == ['python3', '-B', 'Scripts/qualify_cli_workflows.py'] and passed:
        # The cases follow the declared commands and options, so their number may only grow.
        data = json.loads(log.strip().splitlines()[-1])
        passed = data['status'] == 'passed' and data['failed'] == 0 and data['observed'] >= 147 and data['skipped'] in (0, 14)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_providers.py'] and passed:
        data = json.loads(log.strip().splitlines()[-1])
        passed = data['status'] == 'passed' and (data['observed'], data['passed'], data['failed']) == (37, 37, 0) and data['input_unchanged'] and data['static_no_network_client_or_model_session'] and len(data['frozen_inputs']) == 6
    if command[:3] == ['python3', '-B', 'Scripts/qualify_cli_cases.py'] and passed:
        data = json.loads(log.strip().splitlines()[-1])
        expected = {'C1':12,'C2':38,'C3':17,'C4':38,'C5':6}[command[command.index('--gate')+1]]
        passed = data['observed'] == data['passed'] == expected and data['failed'] == data['policy'] == data['blocked'] == 0
    if command == ['swift', 'package', 'dump-package'] and passed:
        d = json.loads(log)
        passed = sorted(p['name'] for p in d['products']) == ['JSON', 'JSONBridges', 'JSONCBOR', 'JSONCodeGen', 'JSONCommands', 'JSONFoundationModels', 'JSONInspection', 'JSONPatch', 'JSONPath', 'JSONRendering', 'JSONSchema', 'JSONSchemaDSL', 'JSONSchemaExamples', 'JSONStreaming', 'JSONTransform', 'JSONValueDSL', 'swift-json'] and not d['dependencies'] and d['swiftLanguageVersions'] == ['6'] and d['toolsVersion']['_version'] == '6.2.0' and d['platforms'] == [{'options': [], 'platformName': 'macos', 'version': '15.0'}, {'options': [], 'platformName': 'ios', 'version': '18.0'}, {'options': [], 'platformName': 'tvos', 'version': '18.0'}, {'options': [], 'platformName': 'watchos', 'version': '11.0'}, {'options': [], 'platformName': 'visionos', 'version': '2.0'}]
        passed = passed and {p['name']: p['targets'] for p in d['products']} == dict({name: [name] for name in ['JSON', 'JSONSchema', 'JSONSchemaExamples', 'JSONStreaming', 'JSONPatch', 'JSONRendering', 'JSONBridges', 'JSONPath', 'JSONInspection', 'JSONTransform', 'JSONValueDSL', 'JSONSchemaDSL', 'JSONFoundationModels', 'JSONCommands', 'JSONCodeGen', 'JSONCBOR']}, **{'swift-json': ['JSONCLI']})
        targets = {t['name']: t for t in d['targets']}
        passed = passed and set(targets) == {'JSON', 'JSONNavigationTests', 'JSONPath', 'JSONPathTests', 'JSONInspection', 'JSONInspectionTests', 'JSONIntegrationTests', 'JSONBridges', 'JSONBridgesTests', 'JSONSchema', 'JSONSchemaExamples', 'JSONSchemaExamplesTests', 'JSONStreaming', 'JSONPatch', 'JSONRendering', 'JSONRegexRuntime', 'JSONTests', 'JSONSchemaTests', 'JSONStreamingTests', 'JSONPatchTests', 'JSONRenderingTests', 'JSONRegexRuntimeTests', 'JSONFilterRuntime', 'JSONCLIEngine', 'JSONCLIHost', 'JSONCommands', 'JSONCommandsTests', 'JSONCodeGen', 'JSONCodeGenTests', 'JSONCBOR', 'JSONCBORTests', 'JSONCLI', 'JSONCLITests', 'JSONTransform', 'JSONTransformTests', 'JSONDSLCore', 'JSONValueDSL', 'JSONSchemaDSL', 'JSONDSLTests', 'JSONFoundationModels', 'JSONFoundationModelsTests'} and targets['JSONRendering']['dependencies'] == [{'byName': ['JSON', None]}] and targets['JSONBridges']['dependencies'] == [{'byName': ['JSON', None]}] and targets['JSONFilterRuntime']['dependencies'] == [{'byName': ['JSON', None]}] and targets['JSONCLI']['type'] == 'executable'
        passed = passed and targets['JSONCLIEngine']['dependencies'] == [{'byName':[item,None]} for item in ['JSON','JSONSchema','JSONStreaming','JSONPatch','JSONRendering','JSONFilterRuntime','JSONTransform','JSONPath','JSONInspection','JSONCodeGen','JSONSchemaExamples','JSONCBOR']] and targets['JSONCBOR']['dependencies'] == [{'byName': ['JSON', None]}] and targets['JSONCodeGen']['dependencies'] == [{'byName':[item,None]} for item in ['JSON','JSONSchema']]
        # The public library and the executable share one engine; only the executable links the POSIX host.
        passed = passed and targets['JSONCommands']['dependencies'] == [{'byName':[item,None]} for item in ['JSON','JSONCLIEngine']] and targets['JSONCLI']['dependencies'] == [{'byName':['JSONCLIHost',None]}] and targets['JSONCLIHost']['dependencies'] == [{'byName':[item,None]} for item in ['JSONCLIEngine','JSONFilterRuntime']]
        passed = passed and targets['JSONPath']['type'] == 'regular' and targets['JSONPath']['dependencies'] == [{'byName': ['JSON', None]}, {'byName': ['JSONRegexRuntime', None]}] and targets['JSONPathTests']['type'] == 'test' and targets['JSONPathTests']['dependencies'] == [{'byName': ['JSONPath', None]}, {'byName': ['JSON', None]}]
        passed = passed and targets['JSONInspection']['dependencies'] == [{'byName': ['JSON', None]}] and targets['JSONNavigationTests']['dependencies'] == [{'byName': ['JSONInspection', None]}, {'byName': ['JSON', None]}]
        passed = passed and targets['JSONSchemaExamples']['dependencies'] == [{'byName': ['JSON', None]}, {'byName': ['JSONSchema', None]}] and targets['JSON']['dependencies'] == [] and targets['JSONSchema']['dependencies'] == [{'byName': ['JSON', None]}, {'byName': ['JSONRegexRuntime', None]}]
        passed = passed and targets['JSONTransform']['dependencies'] == [{'byName': ['JSON', None]}, {'byName': ['JSONFilterRuntime', None]}] and targets['JSONTransformTests']['dependencies'] == [{'byName': ['JSON', None]}, {'byName': ['JSONTransform', None]}, {'byName': ['JSONFilterRuntime', None]}]
        passed = passed and targets['JSONInspectionTests']['dependencies'] == [{'byName': ['JSONInspection', None]}, {'byName': ['JSON', None]}]
        for name, dependencies in [('JSONDSLCore', ['JSON']), ('JSONValueDSL', ['JSON', 'JSONDSLCore']), ('JSONSchemaDSL', ['JSON', 'JSONSchema', 'JSONDSLCore']), ('JSONFoundationModels', ['JSON', 'JSONSchema']), ('JSONDSLTests', ['JSON', 'JSONSchema', 'JSONDSLCore', 'JSONValueDSL', 'JSONSchemaDSL'])]:
            passed = passed and targets[name]['dependencies'] == [{'byName': [item, None]} for item in dependencies]
    if command[:3] == ['python3', '-B', 'Scripts/qualify_dual_dsl.py']:
        mode = command[command.index('--mode') + 1]
        passed = passed and ('DUAL_DSL_COMPILER passed negatives=14 configurations=2 mode=' + mode) in log.splitlines()
    if command[:2] == ['swift', 'run'] and 'Examples/Consumer' in command:
        passed = passed and log.splitlines().count('DXB_PUBLIC_CONSUMER passed additions=11 legacy_references=3') == 1
    if command[:2] == ['swift', 'run'] and 'Examples/DualDSL' in command:
        passed = passed and 'DUAL_DSL_CONSUMER passed valid=1 invalid=2 operational=1 exact_keys=2 nested_arrays=1' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_example_matrix.py']:
        passed = passed and 'SCHEMA_EXAMPLES_MATRIX passed schemas=64 certified=512 invalid=64 processes=2' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_example_lifetime.py']:
        passed = passed and 'SCHEMA_EXAMPLES_CORPUS passed mode=owned scopes=128 values=6 exact=1' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_example_advanced.py']:
        passed = passed and 'SCHEMA_EXAMPLES_ADVANCED passed required=10 incomplete=8 profiles=2 seeds=4 per_process=144 processes=2 witnesses=155' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_example_generation.py']:
        passed = passed and 'SCHEMA_EXAMPLES_GENERATION passed cases=24 profiles=2 seeds=4 per_process=192 processes=2 proofs=2' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_example_ownership.py']:
        passed = passed and 'SCHEMA_EXAMPLES_OWNERSHIP passed positive=1 negatives=8' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_schema_examples.py']:
        passed = passed and 'SCHEMA_EXAMPLES_COMPILER passed public_cases=15 negatives=2' in log.splitlines() and 'SCHEMA_EXAMPLES_DOCUMENTATION_COMPILER passed snippets=10 processes=2' in log.splitlines()
    if command == ['swift', 'package', 'show-dependencies', '--format', 'json'] and passed:
        passed = json.loads(log)['dependencies'] == []
    if command[:2] == ['swift', 'run'] and 'CompositionConsumer' in command:
        passed = passed and bool(re.search(r'^COMPOSITION_CONSUMER passed positive=2 negative=4 work=[1-9][0-9]* peak=[1-9][0-9]* version=1$', log, re.MULTILINE))
    if command[:2] == ['swift', 'run'] and 'ProviderConsumer' in command:
        passed = passed and 'PROVIDER_CONSUMER passed cases=14' in log.splitlines()
    if command[:2] == ['swift', 'run'] and 'Tools/MobileQualification' in command:
        passed = passed and all(line in log.splitlines() for line in ['PUBLIC_BEHAVIOR passed fixtures=8', 'STREAM_CANCELLATION passed', 'DISK_PERSISTENCE passed containers=3 rows=8', 'MOBILE_QUALIFICATION passed cases=3'])
    if command[:3] == ['python3', '-B', 'Scripts/verify_testing_events.py']:
        passed = passed and 'TESTING_EVENT_RECEIPTS passed cases=19' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_ergonomics.py']:
        passed = passed and 'ERGONOMICS_COMPILER passed commands=8 guide_fences=3' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_public_graph.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_public_graph_receipt(data)
    if command[:3] in (['python3', '-B', 'Scripts/qualify_graph_context.py'], ['python3', '-B', 'Scripts/qualify_graph.py']):
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_graph_receipt(data, context='qualify_graph_context.py' in command[2])
    if command[:3] == ['python3', '-B', 'Scripts/qualify_structural_acceptance.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_structural_acceptance(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_structural_workflows.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_workflow_consumer(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_store.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_store_consumer(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_store_preparation.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        probes = [x for x in data['commands'] if x.get('expected') is not None]
        passed = passed and data['status'] == 'passed' and len(data['commands']) == 44 and len(probes) == 38
        passed = passed and all(x['passed'] and not x['compiler_crash'] for x in data['commands'])
    if command[:3] == ['python3', '-B', 'Scripts/qualify_navigation_reducer.py']:
        passed = passed and 'REDUCER_CODEGEN passed positive=2 negative=20' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_snapshot.py']:
        passed = passed and 'SNAPSHOT_COMPILER passed configurations=2 consumer_cases=14 address_cases=14 guide_fences=3 negative_probes=18' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_p2_borrowing.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_borrow_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/verify_p2_fixtures.py']:
        passed = passed and 'P2_FIXTURES passed pinned=20 matrix_shapes=9 set_oracles=4 design_only=6' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_exact_projections.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_exact_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_p2.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_private_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_public_projections.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_public_projection_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_projections.py']:
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        probes = [c for c in data['commands'] if c.get('expected_diagnostic')]
        passed = data['status'] == 'passed' and len(data['commands']) == 24 and len(probes) == 14
        passed = passed and all(c['status'] == 'passed' and not c['compiler_crash'] for c in data['commands'])
        passed = passed and all(c['exit_code'] > 0 and any(c['expected_diagnostic'].lower() in d.lower() for d in c['primary_diagnostics']) for c in probes)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_inspection.py']:
        passed = passed and 'INSPECTION_COMPILER passed configurations=2 consumer_cases=12 address_cases=12 guide_fences=3 negative_probes=8' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/qualify_navigation.py']:
        passed = passed and 'NAVIGATION_COMPILER passed configurations=2 consumer_cases=18 negative_probes=8' in log.splitlines()
    if command[:3] == ['python3', '-B', 'Scripts/verify_html_assets.py']:
        passed = passed and 'JSONHTML_ASSETS passed count=3' in log.splitlines()
    if 'Scripts/test_qualification_harness.py' in command:
        passed = passed and re.search(r'^HARNESS_TESTS passed cases=[1-9][0-9]*$', log, re.MULTILINE) is not None
    if command[:3] == ['python3', '-B', 'Scripts/qualify_jsonpath_public.py']:
        from qualify_jsonpath_public import MARKER
        passed = passed and log.splitlines().count(MARKER) == 1
    if command[:3] == ['python3', '-B', 'Scripts/qualify_jsonpath_cli.py']:
        from qualify_jsonpath_cli import MARKER, check_receipt
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and log.splitlines().count(MARKER) == 1 and check_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_platform_floor.py']:
        from qualify_platform_floor import check_receipt
        data = json.loads((ROOT / command[command.index('--output') + 1] / 'receipt.json').read_text())
        passed = passed and check_receipt(data)
    if command[:3] == ['python3', '-B', 'Scripts/qualify_transform_selection.py']:
        data = json.loads(log.strip().splitlines()[-1])
        passed = passed and data['status'] == 'passed' and len(data['commands']) == 20 and all(x['passed'] for x in data['commands']) and data['witnesses_per_configuration'] == 10 and data['negative_fixture_invocations'] == 14 and data['compiled_guide_fences'] == 1
    if command[:3] == ['python3', '-B', 'Scripts/qualify_transform_bindings.py']:
        data = json.loads(log.strip().splitlines()[-1])
        passed = passed and data['status'] == 'passed' and len(data['commands']) == 8 and all(x['passed'] for x in data['commands']) and data['witnesses_per_configuration'] == 6 and data['negative_fixture_invocations'] == 4 and data['compiled_guide_fences'] == 1
    return passed, counts

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lane', choices=LANES, required=True)
    parser.add_argument('--output')
    parser.add_argument('--skip-host-measurements', action='store_true', help='For WASI runtime qualification only: record optional host timings as NOT RUN.')
    args = parser.parse_args()
    if args.skip_host_measurements and args.lane != 'wasm':
        parser.error('--skip-host-measurements applies only to WASI lanes')
    output = ROOT / (args.output or '.build/ci/' + args.lane)
    output.mkdir(parents=True, exist_ok=True)
    identity = refresh_cli_identity()
    inputs = snapshot()
    repository = subprocess.run(['git', 'rev-parse', '--show-toplevel'], cwd=ROOT, capture_output=True, text=True)
    is_checkout = repository.returncode == 0 and pathlib.Path(repository.stdout.strip()).resolve() == ROOT.resolve()
    commit = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=ROOT, capture_output=True, text=True) if is_checkout else None
    if args.lane == 'source-preflight':
        # Source-only Python checks do not claim a native toolchain or manifest pass.
        environment = {'schema_version': 1, 'status': 'passed', 'scope': 'source-only',
                       'os': sys.platform, 'python': sys.version, 'manifest_compiled': False}
    else:
        environment = collect_linux() if args.lane.startswith('linux') or (args.lane == 'composition' and sys.platform == 'linux') else collect()
    receipt = {'schema_version': 1, 'lane': args.lane, 'status': 'blocked', 'environment': environment, 'started_utc': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'git_commit': commit.stdout.strip() if commit is not None and commit.returncode == 0 else None, 'github_run_id': os.environ.get('GITHUB_RUN_ID'), 'source_inputs': inputs, 'source_manifest_sha256': hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest(), 'cli_identity': identity, 'commands': []}
    def save():
        (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    save()
    if receipt['environment']['status'] != 'passed':
        print(json.dumps(receipt['environment'], indent=2))
        return 2
    receipt['status'] = 'running'
    for index, command in enumerate(commands(args.lane, output)):
        if args.skip_host_measurements and command[:3] == ['python3', '-B', 'Scripts/wasm_support.py']:
            command += ['--skip-host-measurements']
        plugin_path = os.environ.get('SWIFT_JSON_TESTING_PLUGIN_PATH')
        if command[:2] == ['swift', 'test'] and plugin_path:
            command += ['-Xswiftc', '-plugin-path', '-Xswiftc', plugin_path]
        event_path = output / ('command-%02d.events.jsonl' % index) if command[:2] == ['swift', 'test'] else None
        if event_path is not None:
            event_path.unlink(missing_ok=True)
            command = command + ['--event-stream-output-path', str(event_path.relative_to(ROOT))]
        print('Running ' + ' '.join(command), flush=True)
        log_path = output / ('command-%02d.log' % index)
        with log_path.open('w') as stream:
            try:
                result = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT, timeout=21600 if args.lane == 'wasm' else ARCHIVE_COMMAND_TIMEOUT_SECONDS if args.lane in ('archive', 'archive-pr') else 1800)
                code = result.returncode
            except (OSError, subprocess.TimeoutExpired) as error:
                stream.write('\n' + str(error) + '\n')
                code = None
        log = log_path.read_text(errors='replace').replace(str(ROOT), '.')
        log_path.write_text(log)
        events = None
        event_error = None
        try:
            if event_path is not None:
                events = read_events(event_path.read_text())
            passed, counts = check_result(command, code, log, events=events)
        except (OSError, KeyError, ValueError, TypeError) as error:
            passed, counts = False, []
            event_error = str(error)
        entry = {'command': [x.replace(str(ROOT), '.') for x in command], 'exit_code': code, 'status': 'passed' if passed else 'failed', 'log': log_path.relative_to(ROOT).as_posix(), 'log_sha256': hashlib.sha256(log_path.read_bytes()).hexdigest(), 'swift_testing_function_counts': counts, 'parameterized_case_invocations': sum(int(n) for n in re.findall(r'with (\d+) test cases passed', log))}
        if events is not None:
            entry['console_parameterized_case_invocations'] = entry['parameterized_case_invocations']
            entry['parameterized_case_invocations'] = events['parameter_case_invocations']
            entry['swift_testing_events'] = dict(events, path=event_path.relative_to(ROOT).as_posix(), sha256=hashlib.sha256(event_path.read_bytes()).hexdigest())
        if event_error is not None:
            entry['event_error'] = event_error
        if not passed:
            # Keep raw logs in the receipt artifact, but expose a bounded cause
            # in the job log instead of making a successful process look red.
            entry['failure_kind'] = ('process_exit' if code != 0 else
                                     'event_receipt' if event_error is not None else 'qualification_contract')
            if events is not None and command[:2] == ['swift', 'test']:
                package = command[command.index('--package-path') + 1] if '--package-path' in command else None
                expected = set(inventory(root=ROOT / package if package else ROOT))
                executed = set(events['function_names'])
                entry['missing_functions'] = sorted(expected - executed)[:50]
                entry['unexpected_functions'] = sorted(executed - expected)[:50]
        receipt['commands'].append(entry)
        print(json.dumps(entry), flush=True)
        if not passed:
            receipt['status'] = 'failed'
            break
        save()
    else:
        receipt['status'] = 'passed'
    if receipt['status'] == 'passed' and args.lane in ('native', 'linux'):
        try:
            receipt['materialized_outcomes'] = materialized_outcomes(output)
        except (OSError, KeyError, ValueError, TypeError) as error:
            receipt['status'] = 'failed'
            receipt['evidence_error'] = str(error)
            print('Native evidence failed: ' + str(error), flush=True)
    if receipt['status'] == 'passed' and args.lane == 'wasm':
        try:
            wasi = json.loads((output / 'probes/wasi.json').read_text())
            if wasi['status'] != 'passed' or wasi['root_counts'] != platform_counts('wasi', exclude=WASI_EXCLUDED):
                raise ValueError('Missing WASI qualification boundary')
            receipt['materialized_wasi'] = {'path':'probes/wasi.json','sha256':hashlib.sha256((output / 'probes/wasi.json').read_bytes()).hexdigest()}
        except (OSError,KeyError,ValueError,TypeError) as error:
            receipt['status'] = 'failed'; receipt['evidence_error'] = str(error)
    if receipt['status'] == 'passed' and args.lane == 'archive-pr':
        try:
            validate_consumer_reproduction(output / 'reproduction', inputs, receipt['github_run_id'])
            receipt['materialized_consumer_reproduction'] = {
                'scope_id': 'consumer', 'path': 'reproduction/reproduction.json',
                'sha256': hashlib.sha256((output / 'reproduction/reproduction.json').read_bytes()).hexdigest()}
        except (OSError, KeyError, ValueError, TypeError, TarError) as error:
            receipt['status'] = 'failed'; receipt['evidence_error'] = str(error)
    if receipt['status'] == 'passed' and args.lane == 'archive':
        try:
            reproduction = json.loads((output / 'reproduction/reproduction.json').read_text())
            native_path = output / 'reproduction/native/receipt.json'
            native = json.loads(native_path.read_text())
            candidate = output / 'reproduction/candidate.tar.gz'
            if (reproduction['status'] != 'passed' or reproduction['scope_id'] != 'full-native'
                or reproduction['child_lane'] != 'native' or native['lane'] != 'native'
                or not reproduction['outside_git_verified']
                or not reproduction['byte_equal_rebuild'] or not reproduction['byte_equal_extracted_rebuild']
                or reproduction['archive_sha256'] != hashlib.sha256(candidate.read_bytes()).hexdigest()
                or reproduction['native_receipt_sha256'] != hashlib.sha256(native_path.read_bytes()).hexdigest()
                or native['status'] != 'passed' or native['git_commit'] is not None
                or not native['source_inputs_unchanged'] or native['source_inputs'] != inputs
                or reproduction['native_commands'] != len(commands('native', output))):
                raise ValueError('Missing full source-bound Git-free reproduction')
            receipt['materialized_reproduction'] = {'path': 'reproduction/reproduction.json',
                'sha256': hashlib.sha256((output / 'reproduction/reproduction.json').read_bytes()).hexdigest()}
        except (OSError, KeyError, ValueError, TypeError) as error:
            receipt['status'] = 'failed'; receipt['evidence_error'] = str(error)
    receipt['source_inputs_unchanged'] = snapshot() == inputs
    if not receipt['source_inputs_unchanged']:
        receipt['status'] = 'failed'
    receipt['finished_utc'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    save()
    return 0 if receipt['status'] == 'passed' else 1

if __name__ == '__main__':
    sys.exit(main())
