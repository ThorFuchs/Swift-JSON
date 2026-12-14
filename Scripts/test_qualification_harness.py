#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Negative coverage/discovery harness tests; never substitutes for Swift behavior."""
import copy
import json
import pathlib
import os
import re
import subprocess
from qualify_release_1_1 import checkout_head
from generate_cli_identity import rendered
from public_check import verify_jsonpath_cts
from verify_iregexp_unicode import verify as verify_iregexp_unicode
import tempfile
import unittest
from unittest.mock import patch
import documentation_catalog
from coverage import executable_objects, shared_objects, validate_export, without_schema_objects
from test_discovery import DISCOVERY, ROOT_COUNTS, PARAMETER_INVOCATIONS, check_root, check_restored, RESTORED_FUNCTIONS
from ci import ARCHIVE_COMMAND_TIMEOUT_SECONDS, check_result, commands, SHARED_TESTS, SHARED_COUNTS
from qualify_native_reproduction import NATIVE_TIMEOUT_SECONDS, CONSUMER_COMMANDS
from qualify_platform_floor import check_receipt as check_floor_receipt, LIBRARIES as FLOOR_LIBRARIES, EXPECTED_PLATFORMS as FLOOR_PLATFORMS, DESTINATIONS as FLOOR_DESTINATIONS
from p2_acceptance import PUBLIC_FUNCTIONS, PUBLIC_SHARED, check_exact_cases, check_exact_receipt
from p2_acceptance import EXPECTED as P2_FUNCTIONS, SHARED as P2_SHARED, BORROW_CHECKS, check_p2_cases, check_borrow_receipt, check_private_receipt
from graph_acceptance import EXPECTED as GRAPH_FUNCTIONS, check_graph_cases, check_graph_receipt, check_public_graph_receipt, PUBLIC_CHECKS as GRAPH_PUBLIC_CHECKS
from store_acceptance import FUNCTIONS as STORE_FUNCTIONS, VECTORS, check_store_tests, check_store_consumer
from projection_acceptance import EXPECTED as PROJECTION_FUNCTIONS, PUBLIC_CHECKS, check_projection_cases, check_public_projection_receipt


def store_markers():
    return '\n'.join(['STORE_VECTOR %s passed driver=%s phase=%s kind=%s' %
        (x['id'],x['execution_kind'],x['expected']['phase'],x['expected']['kind'])
        for x in VECTORS if x['execution_kind'] in ('native-build','strict-parser')]+[
        'STORE_RUNTIME R%02d passed' % n for n in range(1,11)])

AUTOMATIC_NATIVE_SCOPE = "AUTOMATIC: ${{ (github.event_name == 'pull_request' && github.base_ref != 'release/1.6') || (github.event_name == 'push' && github.ref == 'refs/heads/main') }}"
# Automatic development CI runs only the Apple lanes; maintenance and manual runs are full.
SCOPED_NATIVE_LANES = [('apple', 60), ('docs', 60), ('platform-floor', 120)]
FULL_NATIVE_LANES = [('native', 90), ('archive', 90), ('safety', 60), ('docs', 60), ('composition', 60), ('platform-floor', 120)]


def native_lane_sets(preflight):
    """The scoped and full native matrices that the preflight job selects between."""
    found = [json.loads(x) for x in re.findall(r"^            lanes='(\[.*\])'$", preflight, re.M)]
    return [[(x['lane'], x['timeout_minutes']) for x in lanes] for lanes in found]


class HarnessTests(unittest.TestCase):
    def test_cli_limits_probes_explicitly_control_stdin(self):
        import ast
        path = pathlib.Path(__file__).resolve().parent / 'qualify_cli_limits.py'
        tree = ast.parse(path.read_text())
        calls = [node for node in ast.walk(tree) if isinstance(node, ast.Call)
                 and isinstance(node.func, ast.Attribute)
                 and isinstance(node.func.value, ast.Name)
                 and node.func.value.id == 'subprocess' and node.func.attr == 'run']
        self.assertEqual(len(calls), 6)
        eof = ast.dump(ast.parse('subprocess.DEVNULL', mode='eval').body)
        report_calls = 0
        for call in calls:
            with self.subTest(line=call.lineno):
                options = {kw.arg: kw.value for kw in call.keywords}
                self.assertEqual(sum(name in options for name in ('input', 'stdin')), 1,
                                 'each CLI probe must own its stdin')
                if 'input' in options:
                    value = options['input']
                    self.assertFalse(isinstance(value, ast.Constant) and value.value is None)
                else:
                    self.assertEqual(ast.dump(options['stdin']), eof)
                    report_calls += 1
        self.assertEqual(report_calls, 2)
        # Exercise the actual subprocess policy with a deliberately nonempty
        # parent stdin. An inherited descriptor would expose the sentinel.
        import sys
        child = ("import subprocess, sys; "
                 "r = subprocess.run([sys.executable, '-c', "
                 "'import sys; sys.stdout.buffer.write(sys.stdin.buffer.read())'], "
                 "stdin=subprocess.DEVNULL, capture_output=True, timeout=5); "
                 "assert r.returncode == 0; sys.stdout.buffer.write(r.stdout)")
        result = subprocess.run([sys.executable, '-c', child],
                                input=b'unrelated parent input', capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, b'')

    def test_jsonpath_graph_inventory_survives_optimized_location_elision(self):
        from qualify_jsonpath_public import PUBLIC, verify_graph
        symbols = []
        for path in sorted(PUBLIC):
            symbols.append(dict(pathComponents=path.split('.'), accessLevel='public',
                identifier=dict(precise='fixture:' + path), kind=dict(identifier='swift.struct'),
                location=dict(uri='file:///source.swift'), docComment=dict(lines=[dict(text='Documented')])))
        owner = 'JSONPathCompilationFailure.Reason'
        origin = 'fixture:RawRepresentable.hashValue'
        synthesized = origin + '::SYNTHESIZED::fixture:' + owner
        symbols.append(dict(pathComponents=(owner + '.hashValue').split('.'), accessLevel='public',
            identifier=dict(precise=synthesized), kind=dict(identifier='swift.property')))
        graph = dict(module=dict(name='JSONPath'), symbols=symbols, relationships=[
            dict(kind='memberOf', source=synthesized, target='fixture:' + owner,
                sourceOrigin=dict(identifier=origin, displayName='RawRepresentable.hashValue'))])
        self.assertEqual(verify_graph(graph), sorted(PUBLIC))
        stripped = copy.deepcopy(graph)
        for symbol in stripped['symbols']:
            symbol.pop('location', None)
        self.assertEqual(verify_graph(stripped), sorted(PUBLIC))
        for mutation in ('extra', 'duplicate', 'missing', 'undocumented', 'origin', 'private', 'authored-derived'):
            candidate = copy.deepcopy(stripped)
            if mutation == 'extra':
                extra = copy.deepcopy(candidate['symbols'][0])
                extra['pathComponents'] = ['JSONPathCompiler', 'unexpected']
                extra['identifier']['precise'] = 'fixture:unexpected'
                candidate['symbols'].append(extra)
            elif mutation == 'duplicate':
                candidate['symbols'].append(copy.deepcopy(candidate['symbols'][0]))
            elif mutation == 'missing':
                candidate['symbols'].pop(0)
            elif mutation == 'undocumented':
                candidate['symbols'][0].pop('docComment')
            elif mutation == 'origin':
                candidate['relationships'][0].pop('sourceOrigin')
            elif mutation == 'private':
                candidate['symbols'][0]['accessLevel'] = 'internal'
            else:
                candidate['symbols'][-1]['location'] = dict(uri='file:///source.swift')
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                verify_graph(candidate)

    def test_jsonpath_public_gate_rejects_partial_or_incidental_results(self):
        from qualify_jsonpath_public import CASES, MARKER, PROBES, verify_consumer, verify_negative
        command = ['python3', '-B', 'Scripts/qualify_jsonpath_public.py', '--output', 'unused']
        self.assertTrue(check_result(command, 0, MARKER)[0])
        for code, text in [(1, MARKER), (0, ''), (0, MARKER+'\n'+MARKER), (0, MARKER.replace('negative_probes=20', 'negative_probes=19'))]:
            self.assertFalse(check_result(command, code, text)[0])
        good = '\n'.join('JSONPATH_PUBLIC_CHECK '+case+' passed' for case in CASES) + '\nJSONPATH_PUBLIC_CONSUMER passed cases=8'
        self.assertEqual(verify_consumer(good), list(CASES))
        with self.assertRaises(ValueError):
            verify_consumer(good.replace('JSONPATH_PUBLIC_CHECK exact passed', ''))
        expected = PROBES['ast'][1]
        self.assertTrue(verify_negative(1, 'probe.swift:1:1: error: '+expected, expected))
        self.assertFalse(verify_negative(0, 'probe.swift:1:1: error: '+expected, expected))
        self.assertFalse(verify_negative(1, 'probe.swift:1:1: error: no such module JSONPath', expected))
        self.assertFalse(verify_negative(1, 'Stack dump:\nprobe.swift:1:1: error: '+expected, expected))

    def test_iregexp_unicode_reference_and_runtime_fail_closed(self):
        import shutil
        source = pathlib.Path(__file__).resolve().parents[1]
        table = pathlib.Path('Sources/JSONRegexRuntime/RegexUnicodeTables.swift')
        provenance = pathlib.Path('Documentation/Qualification/UnicodeProvenance.json')
        self.assertEqual(verify_iregexp_unicode(source)['categories'], 36)
        for control in ('alias', 'interval', 'version', 'provenance', 'ucd_bytes'):
            with self.subTest(control=control), tempfile.TemporaryDirectory() as work:
                root = pathlib.Path(work)
                for path in (table, provenance):
                    (root / path).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(source / path, root / path)
                if control == 'provenance':
                    record = json.loads((root / provenance).read_text())
                    next(row for row in record['inputs'] if row['path'] == 'extracted/DerivedGeneralCategory.txt')['sha256'] = 'wrong'
                    (root / provenance).write_text(json.dumps(record))
                elif control == 'ucd_bytes':
                    ucd = root / 'DerivedGeneralCategory.txt'
                    ucd.write_bytes(b'wrong')
                    with self.assertRaises(ValueError):
                        verify_iregexp_unicode(root, ucd=ucd)
                    continue
                else:
                    text = (root / table).read_text()
                    if control == 'alias':
                        old, new = '    ("L", 6),', '    ("L", 0),'
                    elif control == 'interval':
                        old, new = '        [0x0,0x1f,0x7f,0x9f],', '        [0x0,0x1e,0x7f,0x9f],'
                    else:
                        old, new = 'version = "13.0.0"', 'version = "14.0.0"'
                    self.assertIn(old, text)
                    (root / table).write_text(text.replace(old, new, 1))
                with self.assertRaises(ValueError):
                    verify_iregexp_unicode(root)

    def test_jsonpath_cts_original_bytes_and_inventory_fail_closed(self):
        import shutil
        source = pathlib.Path(__file__).resolve().parents[1] / 'Tests/Fixtures/External/jsonpath'
        verify_jsonpath_cts(source)
        for control in ('missing', 'changed_bytes', 'wrong_revision', 'changed_pin', 'extra_file'):
            with self.subTest(control=control), tempfile.TemporaryDirectory() as work:
                fixture = pathlib.Path(work) / 'fixture'
                shutil.copytree(source, fixture)
                manifest = fixture / 'manifest.json'
                if control == 'missing':
                    (fixture / 'NOTICE').unlink()
                elif control == 'changed_bytes':
                    with (fixture / 'cts.json').open('ab') as stream:
                        stream.write(b' ')
                elif control == 'extra_file':
                    (fixture / 'unexpected.json').write_text('{}')
                else:
                    record = json.loads(manifest.read_text())
                    if control == 'wrong_revision':
                        record['commit'] = 'wrong'
                    else:
                        record['files'][0]['blob_sha'] = 'wrong'
                    manifest.write_text(json.dumps(record))
                with self.assertRaises((OSError, ValueError)):
                    verify_jsonpath_cts(fixture)

    def test_platform_floor_receipt_rejects_missing_duplicate_and_failed_commands(self):
        prefixes = [prefix for _, _, prefix in FLOOR_DESTINATIONS]
        self.assertEqual(prefixes, ['ios', 'ios-simulator', 'tvos', 'tvos-simulator', 'watchos', 'watchos-simulator',
                                    'visionos', 'visionos-simulator'])
        names = ['manifest', 'macos-consumer-debug', 'macos-consumer-release'] + [prefix + '-consumer' for prefix in prefixes]
        names += [prefix + '-' + library for prefix in prefixes for library in FLOOR_LIBRARIES]
        receipt = dict(status='passed', libraries=FLOOR_LIBRARIES, platforms=FLOOR_PLATFORMS,
                       commands=[dict(name=name, exit=0) for name in names])
        self.assertTrue(check_floor_receipt(receipt))
        self.assertFalse(check_floor_receipt(dict(receipt, commands=receipt['commands'][:-1])))
        self.assertFalse(check_floor_receipt(dict(receipt, commands=receipt['commands'][:-1] + receipt['commands'][:1])))
        self.assertFalse(check_floor_receipt(dict(receipt, commands=[dict(name=name, exit=1 if name == 'ios-JSON' else 0) for name in names])))
        self.assertFalse(check_floor_receipt(dict(receipt, platforms=[])))
        self.assertFalse(check_floor_receipt(dict(receipt, commands=[c for c in receipt['commands'] if c['name'] != 'watchos-consumer'])))

    def workflow_jobs(self, filename):
        text = (pathlib.Path(__file__).resolve().parents[1]/'.github/workflows'/filename).read_text()
        # Inspect this repository's authored job blocks, not a general YAML parser.
        jobs = dict(re.findall(r'^  (\w+):\n(.*?)(?=^  \w+:\n|\Z)', text.split('jobs:\n',1)[1], re.M|re.S))
        return text, jobs

    def test_required_workflow_contexts_wait_for_complete_execution_matrices(self):
        output = pathlib.Path(__file__).resolve().parents[1] / '.build/ci/source-preflight'
        self.assertEqual(commands('source-preflight', output), [
            ['python3', '-B', 'Scripts/public_check.py'],
            ['python3', '-B', 'Scripts/generate_cli_identity.py', '--check'],
            ['python3', '-B', 'Scripts/test_qualification_harness.py'],
            ['python3', '-B', 'Scripts/verify_testing_events.py'],
        ])
        for filename, execution, name in [
            ('native.yml', None, 'Native / ${{ matrix.lane }}'),
            ('linux.yml', '[linux, linux-safety, composition]', 'Linux / qualification'),
        ]:
            with self.subTest(workflow=filename):
                _, jobs = self.workflow_jobs(filename)
                preflight = jobs['preflight']
                self.assertIn('run: python3 -B Scripts/ci.py --lane source-preflight', preflight)
                self.assertIn('fetch-depth: 0', preflight)
                self.assertIn('persist-credentials: false', preflight)
                self.assertIn('run: test "$(git rev-parse HEAD)" = "$GITHUB_SHA"', preflight)
                self.assertIn('if-no-files-found: error', preflight)
                self.assertIn('path: .build/ci/source-preflight/', preflight)
                self.assertIn('needs: preflight\n', jobs['qualification'])
                if filename == 'native.yml':
                    self.assertIn(AUTOMATIC_NATIVE_SCOPE, preflight)
                    self.assertIn('lanes: ${{ steps.lanes.outputs.lanes }}', preflight)
                    self.assertEqual(native_lane_sets(preflight), [SCOPED_NATIVE_LANES, FULL_NATIVE_LANES])
                    self.assertIn('include: ${{ fromJSON(needs.preflight.outputs.lanes) }}', jobs['qualification'])
                    self.assertNotIn('lane: [', jobs['qualification'])
                    # The scoped Apple lane adds no new evidence kinds: it reuses the
                    # Apple-only native and export commands that Linux cannot run.
                    apple = commands('apple', output)
                    native = commands('native', output)
                    export = commands('export', output)
                    self.assertEqual(apple[0], ['swift', 'build', '--build-tests'])
                    self.assertEqual([apple[1], apple[3]], [export[2], export[4]])
                    self.assertEqual(apple[2], ['swift', 'test', '--filter', 'StructuredApplePDFTests'])
                    self.assertEqual(check_result(apple[2], 0, 'Test run with 2 tests in 1 suite passed'), (True, [2]))
                    self.assertFalse(check_result(apple[2], 0, 'Test run with 1 test in 1 suite passed')[0])
                    self.assertTrue(all(c in native for c in apple[4:]))
                    linux = commands('linux', output)
                    self.assertTrue(all(c not in linux for c in apple[4:-1]))
                    self.assertEqual(commands('archive-consumer', output), CONSUMER_COMMANDS)
                    full = commands('archive', output)
                    scoped = commands('archive-pr', output)
                    self.assertEqual(full[:2], scoped[:2])
                    self.assertEqual(full[-1][:3], ['python3', '-B', 'Scripts/qualify_native_reproduction.py'])
                    self.assertNotIn('--scope', full[-1])
                    self.assertEqual(scoped[-1], full[-1] + ['--scope', 'consumer'])
                else:
                    self.assertIn('lane: '+execution, jobs['qualification'])
                self.assertIn("run: python3 -B Scripts/ci.py --lane '${{ matrix.lane }}'", jobs['qualification'])
                self.assertNotIn("if: matrix.lane == 'composition'", jobs['qualification'])
                self.assertNotIn('--lane composition', jobs['qualification'])
                gate = jobs['required']
                self.assertIn('name: '+name+'\n', gate)
                self.assertIn('needs: [preflight, qualification]\n', gate)
                self.assertIn('if: ${{ always() }}\n', gate)
                if filename == 'native.yml':
                    self.assertIn('lane: [qualification, native, safety, docs]', gate)
                else:
                    self.assertIn('architecture: [x86_64, arm64]', jobs['qualification'])
                    self.assertNotIn('matrix:', gate)

    def test_workflow_gates_reject_failed_cancelled_skipped_and_missing_results(self):
        for filename in ['native.yml', 'linux.yml']:
            text, jobs = self.workflow_jobs(filename)
            self.assertNotIn('continue-on-error', text)
            gate = jobs['required']
            self.assertIn('PREFLIGHT_RESULT: ${{ needs.preflight.result }}', gate)
            self.assertIn('QUALIFICATION_RESULT: ${{ needs.qualification.result }}', gate)
            script = re.findall(r'^        run: (.+)$', gate, re.M)
            self.assertEqual(script, ['test "$PREFLIGHT_RESULT" = success && test "$QUALIFICATION_RESULT" = success'])
            states = ['success', 'failure', 'cancelled', 'skipped', '', 'Success', 'success failure', None]
            for preflight in states:
                for qualification in states:
                    env = dict(os.environ)
                    for key, value in [('PREFLIGHT_RESULT', preflight), ('QUALIFICATION_RESULT', qualification)]:
                        if value is None:
                            env.pop(key, None)
                        else:
                            env[key] = value
                    run = subprocess.run(['bash', '-c', script[0]], env=env, capture_output=True)
                    self.assertEqual(run.returncode == 0, preflight == qualification == 'success',
                                     (filename, preflight, qualification))

    def test_composition_scheduling_preserves_timeouts_pins_artifacts_and_pages_guard(self):
        for filename in ['native.yml','linux.yml']:
            text, jobs = self.workflow_jobs(filename)
            if filename == 'linux.yml':
                self.assertIn("timeout-minutes: ${{ matrix.lane == 'linux' && 90 || 60 }}", jobs['qualification'])
            else:
                self.assertIn('timeout-minutes: ${{ matrix.timeout_minutes }}', jobs['qualification'])
                for lanes in native_lane_sets(jobs['preflight']):
                    self.assertTrue(all(limit == (90 if lane in ('native', 'archive') else 120 if lane == 'platform-floor' else 60) for lane, limit in lanes))
            self.assertIn('fail-fast: false', jobs['qualification'])
            self.assertIn('persist-credentials: false', jobs['qualification'])
            self.assertIn('retention-days: 30', jobs['qualification'])
            self.assertIn('if-no-files-found: error', jobs['qualification'])
            self.assertIn('actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803', text)
            self.assertIn('actions/upload-artifact@b7c566a772e6b6bfb58ed0dc250532a479d7789f', text)
            self.assertIn("branches: [main, 'release/1.6']", text)
            self.assertIn('actions/setup-python@83679a892e2d95755f2dac6acb0bfd1e9ac5d548', jobs['preflight'])
            self.assertIn("python-version: '3.12.16'", jobs['preflight'])
            self.assertIn('retention-days: 30', jobs['preflight'])
        _, native = self.workflow_jobs('native.yml')
        self.assertLess(NATIVE_TIMEOUT_SECONDS, ARCHIVE_COMMAND_TIMEOUT_SECONDS)
        self.assertLess(ARCHIVE_COMMAND_TIMEOUT_SECONDS, 90 * 60)
        self.assertIn("if: github.ref == 'refs/heads/main' && github.event_name != 'pull_request'", native['publish'])
        self.assertIn('needs: [qualification, required]', native['publish'])
        _, linux = self.workflow_jobs('linux.yml')
        self.assertNotIn('publish', linux)
        self.assertIn('swift@sha256:31d14d727f4451f25e29bac9c42563a098c39ac66415e8bad970f48038e38aca', linux['qualification'])
        self.assertIn('actions/setup-python@83679a892e2d95755f2dac6acb0bfd1e9ac5d548', linux['qualification'])
        self.assertIn("python-version: '3.12.16'", linux['qualification'])
        self.assertNotIn('apt-get', linux['qualification'])

    def test_selection_filter_preserves_exact_identity_and_completion_evidence(self):
        ids = [n for n in DISCOVERY['transform_function_ids'] if '.selection' in n]
        self.assertEqual(len(ids), 18)
        command = ['swift','test','--test-product','JSONTransformTests','--filter','selection']
        events = dict(bundle_counts=[18],module_function_counts={'JSONTransformTests':18},function_names=ids,parameter_case_invocations=0)
        self.assertTrue(check_result(command,0,'',events)[0])
        self.assertFalse(check_result(command,0,'',dict(events,function_names=ids[:-1]))[0])
        consumer = ['python3','-B','Scripts/qualify_transform_selection.py']
        receipt = dict(status='passed',commands=[dict(passed=True)]*20,witnesses_per_configuration=10,negative_fixture_invocations=14,compiled_guide_fences=1)
        self.assertTrue(check_result(consumer,0,json.dumps(receipt))[0])
        for broken in [dict(receipt,commands=receipt['commands'][:-1]),dict(receipt,negative_fixture_invocations=0),dict(receipt,compiled_guide_fences=0)]:
            self.assertFalse(check_result(consumer,0,json.dumps(broken))[0])

    def test_transform_binding_discovery_rejects_incomplete_duplicate_and_foreign_events(self):
        ids = DISCOVERY['transform_function_ids']
        command = ['swift', 'test', '--test-product', 'JSONTransformTests']
        events = dict(bundle_counts=[59], module_function_counts={'JSONTransformTests':59},
                      function_names=ids, parameter_case_invocations=0)
        self.assertTrue(check_result(command, 0, '', events)[0])
        for broken in [dict(events,function_names=ids[:-1]),dict(events,function_names=ids+ids[:1]),
                       dict(events,module_function_counts={'JSONTests':59}),dict(events,parameter_case_invocations=1)]:
            self.assertFalse(check_result(command, 0, '', broken)[0])
        shared = [n for n in ids if 'bindingShared' in n or 'selectionShared' in n or 'jtxPlanIsSendableAndExecutionsHaveIndependentHealth' in n]
        thread = command + ['--sanitize', 'thread']
        self.assertTrue(check_result(thread, 0, '', dict(events,bundle_counts=[4],module_function_counts={'JSONTransformTests':4},function_names=shared))[0])

    def test_acceptance18_discovery_preserves_exact_public_pipeline_identities(self):
        names = DISCOVERY['structural_acceptance_function_ids']
        self.assertEqual(len(names), 9)
        self.assertEqual(len(DISCOVERY['integration_function_ids']), 43)
        events = dict(bundle_counts=[9], module_function_counts={'JSONIntegrationTests':9},
                      function_names=names, parameter_case_invocations=0)
        command = ['swift','test','--test-product','JSONIntegrationTests','--filter','acceptance18']
        self.assertTrue(check_result(command, 0, '', events)[0])
        full = dict(events, bundle_counts=[43], module_function_counts={'JSONIntegrationTests':43}, function_names=DISCOVERY['integration_function_ids'])
        full_command = ['swift','test','--test-product','JSONIntegrationTests','--filter','JSONIntegrationTests']
        self.assertTrue(check_result(full_command, 0, '', full)[0])
        self.assertFalse(check_result(full_command, 0, '', dict(full,function_names=full['function_names'][:-1]))[0])
        for broken in [dict(events, function_names=names[:-1]), dict(events, function_names=names+names[:1]),
                       dict(events, module_function_counts={'JSONInspectionTests':9}), dict(events, parameter_case_invocations=1)]:
            self.assertFalse(check_result(command, 0, '', broken)[0])

    def test_capacity18_does_not_convert_refusals_or_incomplete_boundaries_to_passes(self):
        from qualify_structural_acceptance import MATRIX, validate_capacity, validate_fixtures
        cells = []
        for identifier in MATRIX['cells']:
            operation, count = identifier.rsplit('-',1); count=int(count)
            cells.append(dict(id=identifier, operation=operation, requests=count,
                fixture='chain-%d.json' % count if operation=='follow-chain' else 'fixed-eight.json',
                outcome='completed', report=dict(work=1,nodes=1,retained=32,peak=32),
                independentSingles=None if operation=='follow-chain' else dict(workSum=count,nodesSum=count,maximumInvocationRetained=32,maximumInvocationPeak=32),
                requestBoundary=True,workBoundary=True,retentionBoundary=True))
        data=dict(schemaVersion=1,profile='balanced',cells=cells)
        self.assertTrue(validate_capacity(data))
        refused=copy.deepcopy(data);refused['cells'][-1]=dict(refused['cells'][-1],outcome='operational_error',report=None,
            requestBoundary=None,workBoundary=None,retentionBoundary=None,errorMetric='workUnits',errorLimit=1,errorAttempted=2,errorStage='construction')
        self.assertTrue(validate_capacity(refused))
        for mode in ['missing','duplicate','fake-boundary','bad-single-count','required-refusal','fake-metric','refusal-as-success','missing-report']:
            bad=copy.deepcopy(refused)
            if mode=='missing':bad['cells'].pop()
            elif mode=='duplicate':bad['cells'][-1]=bad['cells'][0]
            elif mode=='fake-boundary':bad['cells'][0]['workBoundary']=False
            elif mode=='bad-single-count':bad['cells'][0]['independentSingles']['nodesSum']=2
            elif mode=='required-refusal':bad['cells'][3]=dict(bad['cells'][-1],id='follow-chain-1',requests=1,fixture='chain-1.json')
            elif mode=='fake-metric':bad['cells'][-1]['errorMetric']='unrelated'
            elif mode=='refusal-as-success':bad['cells'][-1]['outcome']='completed'
            else:bad['cells'][0]['report']=None
            self.assertFalse(validate_capacity(bad))
        with tempfile.TemporaryDirectory() as temporary:
            directory=pathlib.Path(temporary)
            with self.assertRaisesRegex(ValueError,'inventory'):validate_fixtures(directory)
            for fixture in MATRIX['fixtures']:(directory/fixture['name']).write_bytes(b'corrupt')
            with self.assertRaisesRegex(ValueError,'bytes'):validate_fixtures(directory)

    def test_workflow_discovery_requires_all_exact_identities(self):
        names = DISCOVERY['workflow_function_ids']
        self.assertEqual(len(names), 32)
        events = dict(bundle_counts=[32], module_function_counts={'JSONInspectionTests':32},
                      function_names=names, parameter_case_invocations=0)
        command = ['swift','test','--test-product','JSONInspectionTests','--filter','workflow']
        self.assertTrue(check_result(command, 0, '', events)[0])
        for broken in [dict(events, function_names=names[:-1]), dict(events, function_names=names+names[:1]),
                       dict(events, parameter_case_invocations=1), dict(events, bundle_counts=[21])]:
            self.assertFalse(check_result(command, 0, '', broken)[0])

    def test_workflow_consumer_rejects_missing_witnesses_or_incidental_diagnostics(self):
        from qualify_structural_workflows import CASES, PROBES, check_receipt
        data = dict(status='passed', commands=[dict(name=c+'-'+name, passed=True, compiler_crash=False,
            exit=1 if name in PROBES else 0, expected=PROBES[name][1] if name in PROBES else None,
            primary_diagnostics=[PROBES[name][1]] if name in PROBES else [])
            for c in ['debug','release'] for name in ['consumer','binpath','guide',*PROBES]],
            consumer_results={c:dict(cases=sorted(CASES),work_units=1,logical_retained_bytes=1) for c in ['debug','release']})
        self.assertTrue(check_receipt(data))
        for mode in ['missing-command','missing-case','incidental','crash']:
            bad=copy.deepcopy(data)
            if mode == 'missing-command': bad['commands'].pop()
            elif mode == 'missing-case': bad['consumer_results']['release']['cases'].pop()
            elif mode == 'incidental': bad['commands'][3]['primary_diagnostics']=['unrelated error']
            else: bad['commands'][3]['compiler_crash']=True
            self.assertFalse(check_receipt(bad))

    def test_scoped_catalog_check_cannot_weaken_the_full_site_inventory(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary).resolve()
            source = root / 'Sources/JSONNavigation/Probe.swift'
            source.parent.mkdir(parents=True); source.write_text('public struct Probe {}\n')
            graphs = root / 'graphs'; graphs.mkdir()
            symbol = dict(location=dict(uri=source.as_uri()), kind=dict(identifier='swift.struct'),
                accessLevel='public', identifier=dict(precise='probe'), names=dict(title='Probe'),
                pathComponents=['Probe'], docComment=dict(lines=[dict(text='A scoped probe.')]))
            graph = graphs / 'JSONNavigation.symbols.json'
            graph.write_text(json.dumps(dict(module=dict(name='JSONNavigation'), symbols=[symbol])))
            with patch.object(documentation_catalog, 'ROOT', root):
                with self.assertRaisesRegex(ValueError, 'No authored symbols for JSON'):
                    documentation_catalog.public_symbols(graphs)
                with patch.object(documentation_catalog, 'CATALOGS', ('JSONNavigation',)):
                    symbols = documentation_catalog.public_symbols(graphs)
                    self.assertEqual(len(symbols), 1)
                    self.assertEqual(documentation_catalog.verify_comments(symbols)['errors'], [])
                    symbol['accessLevel'] = 'package'
                    graph.write_text(json.dumps(dict(module=dict(name='JSONNavigation'), symbols=[symbol])))
                    with self.assertRaisesRegex(ValueError, 'Non-public symbol'):
                        documentation_catalog.public_symbols(graphs)
            self.assertEqual(len(documentation_catalog.CATALOGS), 14)

    def test_store_requires_exact_engine_vectors_runtime_and_compiler_primary_diagnostics(self):
        events = dict(function_names=sorted(STORE_FUNCTIONS), module_function_counts={'JSONInspectionTests':12},
            parameterized_functions={'storeD1NativeVector(id:)':65}, parameter_case_invocations=65)
        log = store_markers()
        self.assertTrue(check_store_tests(events, log, scoped=True))
        for broken in [log.replace('D001','D999'), log+'\n'+log.splitlines()[0],
                       log.replace('driver=native-build','driver=python-premise'), log.replace('R10 passed','R10 skipped')]:
            self.assertFalse(check_store_tests(events, broken, scoped=True))
        self.assertFalse(check_store_tests(dict(events,function_names=sorted(STORE_FUNCTIONS)[:-1]),log))
        self.assertFalse(check_store_tests(dict(events,parameterized_functions={'storeD1NativeVector(id:)':64}),log,scoped=True))
        valid = dict(status='passed',commands=[dict(name=str(i),passed=True,compiler_crash=False,
            expected='inaccessible' if i<16 else None,exit=1 if i<16 else 0,
            primary_diagnostics=['inaccessible'] if i<16 else []) for i in range(26)],
            vector_compiler_results=[dict(id=i,configuration=c,driver='profile-schema/compiler-negative',passed=True)
                for i in ['D051','D053','D069'] for c in ['debug','release']])
        self.assertTrue(check_store_consumer(valid))
        for mode in ['missing','incidental','crash','zero','vector']:
            bad=copy.deepcopy(valid)
            if mode=='missing': bad['commands'].pop()
            elif mode=='incidental': bad['commands'][0]['primary_diagnostics']=['unrelated error']
            elif mode=='crash': bad['commands'][0]['compiler_crash']=True
            elif mode=='zero': bad['commands'][0]['exit']=0
            else: bad['vector_compiler_results'].pop()
            self.assertFalse(check_store_consumer(bad))

    def test_public_projection_receipt_rejects_incomplete_and_incidental_successes(self):
        valid = dict(status='passed', commands=[dict(name=str(i), status='passed',
            compiler_crash=False, expected_diagnostic='inaccessible' if i < 18 else None,
            primary_diagnostics=['inaccessible'] if i < 18 else [], exit_code=1 if i < 18 else 0)
            for i in range(37)], consumer_results={config: dict(cases=sorted(PUBLIC_CHECKS),
                work_units=1, logical_retained_bytes=1, peak_logical_retained_bytes=1, admitted_nodes=1)
                for config in ['debug', 'release', 'address']})
        self.assertTrue(check_public_projection_receipt(valid))
        broken = copy.deepcopy(valid); broken['commands'].pop()
        self.assertFalse(check_public_projection_receipt(broken))
        broken = copy.deepcopy(valid); broken['commands'][0]['primary_diagnostics'] = ['unrelated warning']
        self.assertFalse(check_public_projection_receipt(broken))
        broken = copy.deepcopy(valid); broken['commands'][0]['compiler_crash'] = True
        self.assertFalse(check_public_projection_receipt(broken))
        broken = copy.deepcopy(valid); broken['commands'][0]['exit_code'] = 0
        self.assertFalse(check_public_projection_receipt(broken))
        for config in ['debug', 'release', 'address']:
            for mode in ['missing', 'duplicate', 'renamed', 'zero-resource']:
                broken = copy.deepcopy(valid); row = broken['consumer_results'][config]
                if mode == 'missing': row['cases'].pop()
                elif mode == 'duplicate': row['cases'][0] = row['cases'][1]
                elif mode == 'renamed': row['cases'][0] = 'unexpected'
                else: row['work_units'] = 0
                self.assertFalse(check_public_projection_receipt(broken))

    def test_full_thread_filter_is_not_misclassified_as_preparation_subset(self):
        names = [module+'.fixture'+str(i)+'()' for module,count in SHARED_COUNTS.items() for i in range(count)]
        names = [n for n in names if not n.startswith('JSONInspectionTests.')]+[
            'JSONInspectionTests.inspectionI17CoverageSpansReplacementAndSharedInvocations()',
            'JSONInspectionTests.snapshotS19NavigationParityAndIndependentInvocations()',
            'JSONInspectionTests.snapshotV22ConcurrentLookupsUseIndependentAdmissionAndHealth()',
            'JSONInspectionTests.projectionP16SharedViewsHaveIndependentHealthAndLegacyStatistics()',
            'JSONInspectionTests.storeR06TerminalQuotasNeverPublishAndImmutableConcurrentHealth()', *sorted(P2_SHARED | PUBLIC_SHARED), 'JSONInspectionTests.graphG30ConcurrentViewsHaveIndependentHealth()', 'JSONInspectionTests.graphGP14ConcurrentQueries()']
        for name in DISCOVERY['dxb_function_ids'] + DISCOVERY['dxc_function_ids'] + DISCOVERY['dxc0305_function_ids']:
            if '.dxbShared' in name or '.dxcShared' in name or '.dxWaveShared' in name:
                module = name.split('.')[0]
                placeholder = next(n for n in names if n.startswith(module+'.fixture'))
                names.remove(placeholder)
                names.append(name)
        events=dict(function_names=names,module_function_counts=SHARED_COUNTS,
            bundle_counts=sorted(SHARED_COUNTS.values()),parameter_case_invocations=0,parameterized_functions={})
        command=['swift','test','--sanitize','thread','--filter',SHARED_TESTS]
        self.assertTrue(check_result(command,0,'STORE_RUNTIME R06 passed',events)[0])
        for bad in [dict(events,parameter_case_invocations=1),dict(events,function_names=names[:-1]),
                    dict(events,module_function_counts=dict(SHARED_COUNTS,JSONNavigationTests=99)),
                    dict(events,bundle_counts=sorted(SHARED_COUNTS.values())[:-1])]:
            self.assertFalse(check_result(command,0,'STORE_RUNTIME R06 passed',bad)[0])

    def test_prepared_entry_rejects_missing_renamed_and_wrong_module_cases(self):
        command = ['swift', 'test', '--filter', 'navigationPreparedD0']
        names = list(DISCOVERY['prepared_entry_function_ids'])
        events = dict(bundle_counts=[10], module_function_counts={'JSONNavigationTests': 10},
                      parameter_case_invocations=0, function_names=names)
        self.assertTrue(check_result(command, 0, '', events)[0])
        for broken in [dict(events, function_names=names[:-1]),
                       dict(events, function_names=names[:-1]+['Other.renamed()']),
                       dict(events, parameter_case_invocations=1),
                       dict(events, bundle_counts=[9]),
                       dict(events, module_function_counts={'WrongModule': 10})]:
            self.assertFalse(check_result(command, 0, '', broken)[0])

    def test_composition_discovery_and_capacity_limits_are_not_blanket_successes(self):
        command = ['swift', 'test', '--package-path', 'Tools/CompositionQualification']
        events = dict(bundle_counts=[5], module_function_counts={'CompositionScaleTests': 5},
                      parameter_case_invocations=0)
        self.assertTrue(check_result(command, 0, '', events)[0])
        for broken in [dict(events, bundle_counts=[4]),
                       dict(events, module_function_counts={'WrongModule': 5}),
                       dict(events, parameter_case_invocations=1)]:
            self.assertFalse(check_result(command, 0, '', broken)[0])
        command = ['python3', '-B', 'Scripts/qualify_composition_scale.py']
        report = dict(status='passed', cells=8, completed_imports=5, operational_refusals=3,
                      adoption_status='bounded_fixtures_only', simple_strategy_capacity_status='blocked',
                      unmet_capacity_targets=['balanced-128-128'])
        self.assertTrue(check_result(command, 0, json.dumps(report))[0])
        for broken in [dict(report, completed_imports=8), dict(report, operational_refusals=0),
                       dict(report, unmet_capacity_targets=[]), dict(report, adoption_status='all_imports_qualified')]:
            self.assertFalse(check_result(command, 0, json.dumps(broken))[0])

        # Combined-source checks must retain both independently owned optional products.
        for module, count, command in [
            ('JSONNavigationTests', 58, ['swift', 'test', '--filter', 'navigation|dxcTraversal']),
            ('JSONInspectionTests', 224, ['swift', 'test', '--filter', 'inspection|snapshot|projectionP|p2|exactProjectionPUB|graphG|store|workflow|dxcInspection']),
            ('JSONSchemaExamplesTests', 99, ['swift', 'test', '--test-product', 'JSONSchemaExamplesTests']),
        ]:
            events = dict(bundle_counts=[count], module_function_counts={module: count},
                          parameter_case_invocations=65 if module == 'JSONInspectionTests' else 0, parameterized_functions={'storeD1NativeVector(id:)':65} if module == 'JSONInspectionTests' else {}, function_names=(sorted(PROJECTION_FUNCTIONS | P2_FUNCTIONS | PUBLIC_FUNCTIONS | GRAPH_FUNCTIONS | STORE_FUNCTIONS) if module == 'JSONInspectionTests' else []) + [x for x in DISCOVERY['dxc_function_ids'] if x.startswith(module+'.')])
            self.assertTrue(check_result(command, 0, store_markers() if module == 'JSONInspectionTests' else '', events)[0])
            for broken in [dict(events, bundle_counts=[count-1]),
                           dict(events, module_function_counts={'WrongModule': count}),
                           dict(events, parameter_case_invocations=1)]:
                self.assertFalse(check_result(command, 0, store_markers() if module == 'JSONInspectionTests' else '', broken)[0])
        policy = DISCOVERY
        for key in ('root_functions', 'portable_root_functions', 'wasi_root_functions'):
            self.assertEqual(policy[key]['JSONNavigationTests'], 58)
            self.assertEqual(policy[key]['JSONSchemaExamplesTests'], 99)
            self.assertEqual(policy[key]['JSONInspectionTests'], 224)
            self.assertEqual(policy[key]['JSONIntegrationTests'], 45)
        for key in ('shared_state_functions', 'portable_shared_state_functions'):
            self.assertEqual(policy[key]['JSONNavigationTests'], 2)
            self.assertEqual(policy[key]['JSONSchemaExamplesTests'], 4)
            self.assertEqual(policy[key]['JSONInspectionTests'], 11)
            self.assertEqual(policy[key]['JSONIntegrationTests'], 12)

    def test_private_projection_identities_cannot_be_missing_renamed_or_duplicated(self):
        names = sorted(PROJECTION_FUNCTIONS)
        self.assertEqual(len(names), 32)
        self.assertTrue(check_projection_cases({'function_names': names}))
        for broken in [names[:-1], names + names[:1],
                       ['WrongModule.' + names[0].split('.', 1)[1]] + names[1:],
                       [names[0].replace('projectionP01', 'projectionP99')] + names[1:]]:
            self.assertFalse(check_projection_cases({'function_names': broken}))
        shared = ['JSONInspectionTests.projectionP16SharedViewsHaveIndependentHealthAndLegacyStatistics()']
        self.assertTrue(check_projection_cases({'function_names': shared}, shared=True))
        self.assertFalse(check_projection_cases({'function_names': []}, shared=True))

    def test_p2_function_identities_are_exact_and_shared_is_separate(self):
        names = sorted(P2_FUNCTIONS)
        self.assertEqual(len(names), 46)
        self.assertTrue(check_p2_cases({'function_names': names}))
        for broken in [names[:-1], names + names[:1], ['WrongModule.' + names[0]] + names[1:],
                       [names[0] + 'renamed'] + names[1:]]:
            self.assertFalse(check_p2_cases({'function_names': broken}))
        self.assertTrue(check_p2_cases({'function_names': sorted(P2_SHARED)}, shared=True))
        self.assertFalse(check_p2_cases({'function_names': names}, shared=True))

    def test_p2_borrow_receipt_rejects_crash_incidental_diagnostic_and_missing_runtime(self):
        names = ['build','path','positive-codegen','escape','send','method','task','external','link','runtime']
        negatives = {'escape','send','method','task','external'}
        valid = dict(status='passed', commands=[dict(name=config+'-'+name, status='passed',
            compiler_crash=False, expected_diagnostic='expected error' if name in negatives else None,
            primary_diagnostics=['expected error'] if name in negatives else [], exit_code=1 if name in negatives else 0)
            for config in ['debug','release'] for name in names],
            runtime_results={c:sorted(BORROW_CHECKS) for c in ['debug','release']})
        self.assertTrue(check_borrow_receipt(valid))
        for mode in ['missing','duplicate','crash','diagnostic','zero','runtime']:
            broken = copy.deepcopy(valid)
            if mode == 'missing': broken['commands'].pop()
            elif mode == 'duplicate': broken['commands'][0]['name'] = broken['commands'][1]['name']
            elif mode == 'crash': broken['commands'][3]['compiler_crash'] = True
            elif mode == 'diagnostic': broken['commands'][3]['primary_diagnostics'] = ['unrelated']
            elif mode == 'zero': broken['commands'][3]['exit_code'] = 0
            else: broken['runtime_results']['release'].pop()
            self.assertFalse(check_borrow_receipt(broken))

        # Build an independent synthetic *harness* fixture, not qualification evidence.
        private_names = ['build','path','positive-codegen','external-set-reducer','external-matrix-reducer','external-accounting',
                         'set-constructor','matrix-constructor','matrix-mutation','link','runtime']
        private = dict(status='passed', commands=[dict(name=c+'-'+n, status='passed',
            compiler_crash=False, expected_diagnostic='inaccessible' if 3 <= i <= 8 else None,
            primary_diagnostics=['inaccessible'] if 3 <= i <= 8 else [], exit_code=1 if 3 <= i <= 8 else 0)
            for c in ['debug','release'] for i,n in enumerate(private_names)],
            runtime_results={c:['set-exact','matrix-exact','zero-shape','typed-refusal','one-admission','independent-read']
                             for c in ['debug','release']})
        self.assertTrue(check_private_receipt(private))
        broken = copy.deepcopy(private); broken['commands'][3]['exit_code'] = 0
        self.assertFalse(check_private_receipt(broken))
        broken = copy.deepcopy(private); broken['runtime_results']['debug'][0] = 'unknown'
        self.assertFalse(check_private_receipt(broken))

    def test_public_exact_identities_and_receipts_are_fail_closed(self):
        names = sorted(PUBLIC_FUNCTIONS)
        self.assertEqual(len(names), 8)
        self.assertTrue(check_exact_cases({'function_names': names}))
        for broken in [names[:-1], names + names[:1], ['Wrong.'+names[0]]+names[1:]]:
            self.assertFalse(check_exact_cases({'function_names': broken}))
        self.assertTrue(check_exact_cases({'function_names': sorted(PUBLIC_SHARED)}, shared=True))
        self.assertFalse(check_exact_receipt({'status': 'passed', 'commands': [], 'consumer_results': {}}))
    def test_graph_identity_and_compiler_receipts_reject_false_success(self):
        names=sorted(GRAPH_FUNCTIONS)
        self.assertEqual(len(names),48)
        self.assertTrue(check_graph_cases({'function_names':names}))
        for broken in [names[:-1],names+names[:1],['WrongModule.'+names[0].split('.',1)[1]]+names[1:]]:
            self.assertFalse(check_graph_cases({'function_names':broken}))
        for context,count,negatives in [(True,18,8),(False,28,18)]:
            commands=[dict(name=str(n),status='passed',compiler_crash=False,exit_code=1 if n<negatives else 0,
                expected_diagnostic='escaping inout' if n<negatives else None,
                primary_diagnostics=['escaping inout'] if n<negatives else []) for n in range(count)]
            valid=dict(status='passed',commands=commands)
            self.assertTrue(check_graph_receipt(valid,context))
            self.assertFalse(check_graph_receipt(dict(valid,commands=commands[:-1]),context))
            for change in [dict(compiler_crash=True),dict(exit_code=0),dict(primary_diagnostics=['unused Task'])]:
                broken=copy.deepcopy(valid);broken['commands'][0].update(change)
                self.assertFalse(check_graph_receipt(broken,context))

    def test_public_graph_receipt_rejects_incomplete_or_incidental_success(self):
        commands=[dict(name=str(i),status='passed',compiler_crash=False,exit_code=1 if i<26 else 0,
            expected_diagnostic='inaccessible' if i<26 else None,primary_diagnostics=['inaccessible'] if i<26 else []) for i in range(45)]
        valid=dict(status='passed',commands=commands,consumer_results={config:dict(cases=sorted(GRAPH_PUBLIC_CHECKS),work_units=1,logical_retained_bytes=1,peak_logical_retained_bytes=1,admitted_nodes=1) for config in ['debug','release','address']})
        self.assertTrue(check_public_graph_receipt(valid))
        broken=copy.deepcopy(valid);broken['commands'].pop();self.assertFalse(check_public_graph_receipt(broken))
        for change in [dict(compiler_crash=True),dict(exit_code=0),dict(primary_diagnostics=['unrelated'])]:
            broken=copy.deepcopy(valid);broken['commands'][0].update(change);self.assertFalse(check_public_graph_receipt(broken))
        for config in ['debug','release','address']:
            for mode in ['missing','duplicate','renamed','zero']:
                broken=copy.deepcopy(valid);row=broken['consumer_results'][config]
                if mode=='missing':row['cases'].pop()
                elif mode=='duplicate':row['cases'][0]=row['cases'][1]
                elif mode=='renamed':row['cases'][0]='unexpected'
                else:row['work_units']=0
                self.assertFalse(check_public_graph_receipt(broken))

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = pathlib.Path(self.temporary.name)
        self.names = ['Sources/JSON/A.swift', 'Sources/JSONPatch/B.swift']
        self.policy = dict(root_functions={'JSONTests':1, 'JSONPatchTests':1},
                           coverage_unmapped={'Sources/JSON/Declaration.swift':'declaration'}, coverage_generated=[])
        for name in [*self.names, *self.policy['coverage_unmapped']]:
            source = self.root / name; source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text('// isolated harness fixture\n')
        summary = {kind:dict(count=2, covered=1) for kind in ['lines','regions','functions']}
        summary.update({kind:dict(count=0, covered=0) for kind in ['branches','mcdc']})
        self.export = dict(data=[dict(files=[dict(filename=str(self.root/name), summary=copy.deepcopy(summary)) for name in self.names])])

    def test_complete_denominator_and_unavailable_counters(self):
        result = validate_export(self.export, self.root, self.policy)
        self.assertEqual(result['authored']['lines'], dict(count=4, covered=2, percent=50))
        self.assertIsNone(result['authored']['branches']['percent'])
        self.assertFalse(result['branch_counters_available'])
        self.assertEqual(set(result['modules']), {'JSON','JSONPatch'})

    def test_integration_bundle_does_not_create_a_library_denominator(self):
        self.policy['root_functions']['JSONIntegrationTests'] = 20
        self.policy['coverage_modules'] = ['JSON', 'JSONPatch']
        result = validate_export(self.export, self.root, self.policy)
        self.assertEqual(set(result['modules']), {'JSON', 'JSONPatch'})
        objects = {name:object() for name in ['JSONSchemaTests/runner', 'JSONIntegrationTests/runner',
            'JSONSchemaTests', 'JSONIntegrationTests', 'JSONSchema', 'JSONTests/runner']}
        self.assertEqual(set(without_schema_objects(objects)), {'JSONTests/runner'})
        self.export['data'][0]['files'].pop()
        with self.assertRaisesRegex(ValueError, 'Incomplete library export'):
            validate_export(self.export, self.root, self.policy)

    def test_module_policy_cannot_hide_a_mapped_library(self):
        self.policy['coverage_modules'] = ['JSON']
        with self.assertRaisesRegex(ValueError, 'module policy differs'):
            validate_export(self.export, self.root, self.policy)

    def test_omitted_module_is_not_a_higher_percentage(self):
        self.export['data'][0]['files'].pop()
        with self.assertRaisesRegex(ValueError, 'Incomplete library export'):
            validate_export(self.export, self.root, self.policy)

    def test_duplicate_mapping_is_rejected(self):
        self.export['data'][0]['files'].append(self.export['data'][0]['files'][0])
        with self.assertRaisesRegex(ValueError, 'duplicate library mapping'):
            validate_export(self.export, self.root, self.policy)

    def test_unknown_library_mapping_is_rejected(self):
        self.export['data'][0]['files'][0]['filename'] = str(self.root/'Sources/JSON/Old.swift')
        with self.assertRaisesRegex(ValueError, 'Unexpected'):
            validate_export(self.export, self.root, self.policy)

    def test_new_mapping_requires_review_of_unmapped_disposition(self):
        entry = copy.deepcopy(self.export['data'][0]['files'][0])
        entry['filename'] = str(self.root/'Sources/JSON/Declaration.swift')
        self.export['data'][0]['files'].append(entry)
        with self.assertRaisesRegex(ValueError, 'classification changed'):
            validate_export(self.export, self.root, self.policy)

    def test_impossible_counters_are_rejected(self):
        for count,covered in [(1,2),(-1,0),(True,0),(2,0.5)]:
            broken = copy.deepcopy(self.export)
            broken['data'][0]['files'][0]['summary']['lines'].update(count=count,covered=covered)
            with self.assertRaisesRegex(ValueError, 'Invalid coverage counter'):
                validate_export(broken, self.root, self.policy)
        broken = copy.deepcopy(self.export)
        broken['data'][0]['files'][0]['segments'] = [[1,1,2**63-1,True,True,False]]
        with self.assertRaisesRegex(ValueError, 'Saturated LLVM coverage counter'):
            validate_export(broken, self.root, self.policy)

    def test_stale_classification_cannot_exclude_a_missing_file(self):
        (self.root/'Sources/JSON/Declaration.swift').unlink()
        with self.assertRaisesRegex(ValueError, 'absent source'):
            validate_export(self.export, self.root, self.policy)

    def test_exact_discovery_rejects_missing_duplicate_and_changed_parameters(self):
        summaries = ['Test run with '+str(n)+' tests in 0 suites passed' for n in ROOT_COUNTS.values()]
        cases = 'with '+str(PARAMETER_INVOCATIONS)+' test cases passed'
        valid = '\n'.join([*summaries,cases])
        self.assertTrue(check_root(valid))
        self.assertTrue(check_result(['swift','test'],0,valid)[0])
        for broken in ['\n'.join([*summaries[:-1],cases]), valid+'\n'+summaries[0], valid.replace(cases,'with 1 test cases passed'), '']:
            self.assertFalse(check_root(broken))
            self.assertFalse(check_result(['swift','test'],0,broken)[0])
        self.assertFalse(check_result(['swift','test'],1,valid)[0])
        identity = {'function_names': sorted(RESTORED_FUNCTIONS)}
        self.assertTrue(check_restored(identity))
        identity['function_names'][0] = 'JSONTests.unrelatedReplacement()'
        self.assertFalse(check_restored(identity))
        harness = ['python3', '-B', 'Scripts/test_qualification_harness.py']
        self.assertTrue(check_result(harness, 0, 'HARNESS_TESTS passed cases=41')[0])
        self.assertFalse(check_result(harness, 0, 'HARNESS_TESTS passed cases=40')[0])
        self.assertFalse(check_result(harness, 0, 'HARNESS_TESTS passed cases=39')[0])
        self.assertFalse(check_result(harness, 0, 'HARNESS_TESTS passed cases=38')[0])
        for stale in ['HARNESS_TESTS passed cases=32', 'HARNESS_TESTS passed cases=31', 'HARNESS_TESTS passed cases=30', 'HARNESS_TESTS passed cases=10', 'HARNESS_TESTS passed cases=11', 'HARNESS_TESTS passed cases=12', 'HARNESS_TESTS passed cases=13', 'HARNESS_TESTS passed cases=14', 'HARNESS_TESTS passed cases=15', 'HARNESS_TESTS passed cases=18', 'HARNESS_TESTS passed cases=19', 'HARNESS_TESTS passed cases=20', 'HARNESS_TESTS passed cases=21', 'HARNESS_TESTS passed cases=25', 'HARNESS_TESTS passed cases=26', 'HARNESS_TESTS passed cases=28', '']:
            self.assertFalse(check_result(harness, 0, stale)[0])
        lifetime = ['python3', '-B', 'Scripts/qualify_schema_example_lifetime.py']
        marker = 'SCHEMA_EXAMPLES_CORPUS passed mode=owned scopes=128 values=6 exact=1'
        self.assertTrue(check_result(lifetime, 0, marker)[0])
        self.assertFalse(check_result(lifetime, 1, marker)[0])
        for stale in ['', marker.replace('128', '1'), marker.replace('exact=1', 'exact=0')]:
            self.assertFalse(check_result(lifetime, 0, stale)[0])
        # Scoped portability lanes retain exact discovery and safety rather
        # than describing an exit-zero subset as full qualification.
        output = pathlib.Path(__file__).resolve().parents[1] / 'Artifacts/HarnessProbe'
        linux = commands('linux-qa', output)
        self.assertEqual(sum(c[:2] == ['swift','test'] for c in linux), 4)
        self.assertTrue(all('--disable-xctest' in c for c in linux if c[:2] == ['swift','test']))
        qa = '\n'.join('Test run with '+str(n)+' tests in 0 suites passed' for n in DISCOVERY['qa_functions'].values())
        self.assertTrue(check_result(linux[4], 0, qa)[0])
        self.assertFalse(check_result(linux[4], 0, qa+'\nTest run with 1 test in 0 suites passed')[0])
        self.assertIn('--scope', commands('wasm-qa', output)[1])
        self.assertNotIn('--scope', commands('wasm', output)[1])
        self.assertEqual(commands('coverage', output), commands('linux-coverage', output))
        linux_full = commands('linux', output)
        self.assertEqual(sum('Scripts/qualify_dual_dsl.py' in c for c in linux_full), 1)
        self.assertFalse(any('Tools/MobileQualification' in c or 'Scripts/qualify_release_1_1.py' in c for c in linux_full))
        self.assertEqual(commands('linux-coverage', output)[1][1:3], ['-B', 'Scripts/coverage.py'])

    def test_darwin_executable_membership_is_exact(self):
        for name in ROOT_COUNTS:
            p = self.root / (name+'.xctest') / 'Contents/MacOS' / name
            p.parent.mkdir(parents=True); p.touch()
        self.assertEqual(set(executable_objects(self.root)),set(ROOT_COUNTS))
        p.unlink()
        with self.assertRaisesRegex(ValueError,'Missing or ambiguous'):
            executable_objects(self.root)

    def test_linux_runner_and_ambiguous_layout(self):
        for name in ROOT_COUNTS:
            (self.root/(name+'-test-runner')).touch()
        self.assertEqual(set(executable_objects(self.root)),set(ROOT_COUNTS))
        self.assertEqual(shared_objects(self.root), {})  # Static-linked backend remains valid.
        targets = set(ROOT_COUNTS) | set(DISCOVERY['coverage_modules'])
        for target in targets: (self.root/(target+'.so')).touch()
        self.assertEqual(set(shared_objects(self.root)), targets)
        (self.root/'libJSON.so').touch()
        with self.assertRaisesRegex(ValueError, 'Ambiguous instrumented library'):
            shared_objects(self.root)
        (self.root/(name+'.xctest')).touch()
        with self.assertRaisesRegex(ValueError,'Missing or ambiguous'):
            executable_objects(self.root)

    def test_checkout_identity_rejects_enclosing_git_and_accepts_own_checkout(self):
        self.assertIsNone(checkout_head(self.root))
        subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', 'init', '-q', str(self.root)], check=True)
        subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false', '-c', 'user.name=Harness', '-c', 'user.email=harness@example.invalid',
                        'commit', '--allow-empty', '-qm', 'owned fixture'], cwd=self.root, check=True)
        expected = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=self.root, text=True).strip()
        self.assertEqual(checkout_head(self.root), expected)
        nested = self.root / 'archive'; nested.mkdir()
        self.assertIsNone(checkout_head(nested))

    def test_cli_identity_ignores_git_time_and_generated_output_but_detects_source_change(self):
        (self.root / 'Package.swift').write_text('// package fixture\n')
        source = self.root / 'Sources/JSONCLIEngine'; source.mkdir(parents=True)
        owned = source / 'CLIReleaseVersion.swift'; owned.write_text('let version = "1.5.1"\n')
        first = rendered(self.root)
        (self.root / '.git').mkdir(); (self.root / '.git/HEAD').write_text('unrelated')
        (source / 'CLIBuildIdentity.swift').write_text('previous generated value')
        self.assertEqual(rendered(self.root), first)
        catalog = self.root / 'Sources/JSONCLIEngine/Documentation.docc'; catalog.mkdir()
        (catalog / 'Guide.md').write_text('# Documentation-only change\n')
        self.assertEqual(rendered(self.root), first)
        owned.write_text('let version = "1.5.2"\n')
        self.assertNotEqual(rendered(self.root), first)

if __name__ == '__main__':
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(HarnessTests))
    print('HARNESS_TESTS '+('passed' if result.wasSuccessful() else 'failed')+' cases='+str(result.testsRun))
    raise SystemExit(0 if result.wasSuccessful() else 1)
