#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Negative tests for the CI harness checks; never substitutes for Swift behavior."""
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
import ci
from ci import ARCHIVE_COMMAND_TIMEOUT_SECONDS, LANES, check_result, check_swift_tests, commands, SHARED_TESTS
from qualify_native_reproduction import NATIVE_TIMEOUT_SECONDS, CONSUMER_COMMANDS
from qualify_platform_floor import check_receipt as check_floor_receipt, LIBRARIES as FLOOR_LIBRARIES, EXPECTED_PLATFORMS as FLOOR_PLATFORMS, DESTINATIONS as FLOOR_DESTINATIONS
from p2_acceptance import check_exact_receipt, BORROW_CHECKS, check_borrow_receipt, check_private_receipt
from graph_acceptance import check_graph_receipt, check_public_graph_receipt, PUBLIC_CHECKS as GRAPH_PUBLIC_CHECKS
from store_acceptance import VECTORS, check_store_vectors, check_store_consumer
from projection_acceptance import PUBLIC_CHECKS, check_public_projection_receipt
import test_inventory


def store_markers():
    return '\n'.join(['STORE_VECTOR %s passed driver=%s phase=%s kind=%s' %
        (x['id'],x['execution_kind'],x['expected']['phase'],x['expected']['kind'])
        for x in VECTORS if x['execution_kind'] in ('native-build','strict-parser')]+[
        'STORE_RUNTIME R%02d passed' % n for n in range(1,11)])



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
            ['python3', '-B', 'Scripts/generate_builtin_metaschemas.py', '--check'],
            ['python3', '-B', 'Scripts/test_qualification_harness.py'],
            ['python3', '-B', 'Scripts/verify_testing_events.py'],
            ['python3', '-B', 'Scripts/verify_html_assets.py'],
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
                    self.assertIn('include: ${{ fromJSON(needs.preflight.outputs.lanes) }}', jobs['qualification'])
                    self.assertIn('lanes: ${{ steps.select.outputs.lanes }}', preflight)
                    self.assertIn('run: python3 -B Scripts/native_lanes.py >> "$GITHUB_OUTPUT"', preflight)
                    self.assertNotIn('lane: [', jobs['qualification'])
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

    def test_native_lane_selection_scopes_pull_requests_and_keeps_full_qualification(self):
        from native_lanes import select
        full = ['native', 'archive', 'safety', 'docs', 'composition', 'platform-floor']
        limits = {'native': 90, 'archive': 90, 'archive-pr': 90, 'platform-floor': 120, 'apple': 60}
        cases = [
            (('pull_request', 'refs/pull/1/merge', 'main', ['Tests/JSONTests/X.swift']), 'pull-request', ['apple']),
            (('pull_request', 'refs/pull/1/merge', 'main', ['Sources/JSON/X.swift']), 'pull-request', ['apple', 'docs']),
            (('pull_request', 'refs/pull/1/merge', 'main', ['README.md']), 'documentation', ['docs']),
            (('pull_request', 'refs/pull/1/merge', 'main', ['Documentation/Site/site.css']), 'documentation', ['docs']),
            (('push', 'refs/heads/main', '', ['Sources/JSON/Documentation.docc/JSON.md', 'Documentation/Identity/logo.png']), 'documentation', ['docs']),
            (('push', 'refs/heads/main', '', []), 'full', ['native', 'archive-pr'] + full[2:]),
            (('push', 'refs/heads/main', '', ['README.md', 'Package.swift']), 'full', ['native', 'archive-pr'] + full[2:]),
            (('pull_request', 'refs/pull/1/merge', 'main', ['Sources/JSON/Value.swift', 'Documentation/Site/site.js']), 'pull-request', ['apple', 'docs']),
            (('pull_request', 'refs/pull/1/merge', 'release/1.6', ['README.md']), 'full', full),
            (('workflow_dispatch', 'refs/heads/main', '', ['README.md']), 'full', full),
            (('pull_request', 'refs/pull/1/merge', 'main', None), 'pull-request', ['apple', 'docs']),
            (('pull_request', 'refs/pull/1/merge', 'release/1.6', []), 'full', full),
            (('push', 'refs/heads/main', '', None), 'full', ['native', 'archive-pr'] + full[2:]),
            (('push', 'refs/heads/release/1.6', '', None), 'full', full),
            (('workflow_dispatch', 'refs/heads/topic', '', None), 'full', full),
        ]
        for arguments, scope, lanes in cases:
            with self.subTest(arguments=arguments):
                actual_scope, actual = select(*arguments)
                self.assertEqual(actual_scope, scope)
                self.assertEqual([lane for lane, _ in actual], lanes)
                for lane, limit in actual:
                    self.assertEqual(limit, limits.get(lane, 60))
        output = pathlib.Path(__file__).resolve().parents[1] / '.build/ci/apple'
        apple = commands('apple', output)
        native = commands('native', output)
        self.assertTrue(all(command in native for command in apple))
        for required in (['swift', 'build', '-c', 'release'], ['swift', 'test'], ['swift', 'test', '-c', 'release'],
                         ['swift', 'test', '--package-path', 'Tools/MobileQualification']):
            self.assertIn(required, apple)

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
        # A later merge must not cancel the main run that publishes the site.
        for filename in ['native.yml', 'linux.yml']:
            text, _ = self.workflow_jobs(filename)
            self.assertIn("cancel-in-progress: ${{ github.event_name == 'pull_request' }}", text)
            self.assertIn("group: ${{ github.workflow }}-${{ github.event_name }}-"
                          "${{ (github.event_name == 'push' || github.event_name == 'pull_request') "
                          "&& github.ref || github.run_id }}", text)
        # Only the stable build is packaged for Pages, and it is rechecked before deployment.
        self.assertLess(native['publish'].index('documentation_release.py --recheck'), native['publish'].index('actions/deploy-pages@'))
        self.assertIn('path: .build/handoff/pages/stable/site\n', native['qualification'])
        self.assertIn('name: documentation-candidate-preview\n          path: .build/handoff/pages/site\n', native['qualification'])
        self.assertNotIn('pages: write', native['qualification'])
        _, linux = self.workflow_jobs('linux.yml')
        self.assertNotIn('publish', linux)
        self.assertIn('swift@sha256:31d14d727f4451f25e29bac9c42563a098c39ac66415e8bad970f48038e38aca', linux['qualification'])
        self.assertIn('actions/setup-python@83679a892e2d95755f2dac6acb0bfd1e9ac5d548', linux['qualification'])
        self.assertIn("python-version: '3.12.16'", linux['qualification'])
        self.assertNotIn('apt-get', linux['qualification'])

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
            source = root / 'Sources/JSONInspection/Navigation/Probe.swift'
            source.parent.mkdir(parents=True); source.write_text('public struct Probe {}\n')
            graphs = root / 'graphs'; graphs.mkdir()
            symbol = dict(location=dict(uri=source.as_uri()), kind=dict(identifier='swift.struct'),
                accessLevel='public', identifier=dict(precise='probe'), names=dict(title='Probe'),
                pathComponents=['Probe'], docComment=dict(lines=[dict(text='A scoped probe.')]))
            graph = graphs / 'JSONInspection.symbols.json'
            graph.write_text(json.dumps(dict(module=dict(name='JSONInspection'), symbols=[symbol])))
            with patch.object(documentation_catalog, 'ROOT', root):
                with self.assertRaisesRegex(ValueError, 'No authored symbols for JSON'):
                    documentation_catalog.public_symbols(graphs)
                with patch.object(documentation_catalog, 'CATALOGS', ('JSONInspection',)):
                    symbols = documentation_catalog.public_symbols(graphs)
                    self.assertEqual(len(symbols), 1)
                    self.assertEqual(documentation_catalog.verify_comments(symbols)['errors'], [])
                    symbol['accessLevel'] = 'package'
                    graph.write_text(json.dumps(dict(module=dict(name='JSONInspection'), symbols=[symbol])))
                    with self.assertRaisesRegex(ValueError, 'Non-public symbol'):
                        documentation_catalog.public_symbols(graphs)
            self.assertEqual(len(documentation_catalog.CATALOGS), 17)

    def test_store_requires_exact_engine_vectors_runtime_and_compiler_primary_diagnostics(self):
        log = store_markers()
        self.assertTrue(check_store_vectors(log))
        for broken in [log.replace('D001','D999'), log+'\n'+log.splitlines()[0],
                       log.replace('driver=native-build','driver=python-premise'), log.replace('R10 passed','R10 skipped')]:
            self.assertFalse(check_store_vectors(broken))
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

    def test_composition_discovery_and_capacity_limits_are_not_blanket_successes(self):
        command = ['python3', '-B', 'Scripts/qualify_composition_scale.py']
        report = dict(status='passed', cells=8, completed_imports=5, operational_refusals=3,
                      adoption_status='bounded_fixtures_only', simple_strategy_capacity_status='blocked',
                      unmet_capacity_targets=['balanced-128-128'])
        self.assertTrue(check_result(command, 0, json.dumps(report))[0])
        for broken in [dict(report, completed_imports=8), dict(report, operational_refusals=0),
                       dict(report, unmet_capacity_targets=[]), dict(report, adoption_status='all_imports_qualified')]:
            self.assertFalse(check_result(command, 0, json.dumps(broken))[0])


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

    def test_public_exact_receipt_is_fail_closed(self):
        self.assertFalse(check_exact_receipt({'status': 'passed', 'commands': [], 'consumer_results': {}}))
    def test_graph_compiler_receipts_reject_false_success(self):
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

    def write_tests(self, module, files):
        directory = self.root / 'Tests' / module
        directory.mkdir(parents=True, exist_ok=True)
        for name, text in files.items():
            (directory / name).write_text(text)

    def test_inventory_reads_functions_conditions_and_literals(self):
        self.write_tests('ProbeTests', {'A.swift': '''import Testing
// @Test func commentedOut() {}
/* @Test func blockComment() {} */
let text = #"@Test func inRawString() {}"#
let empty = #""""#
let block = """
    @Test func inMultiLineString() {}
    """
@Test func plain() {}
@Test("Display name") @MainActor func displayed() async throws {}
@Test(arguments: [1, 2]) func values(value: Int) {}
@Test(arguments: [(1, 2)]) private func pairs(_ a: Int, b: Int) {}
#if canImport(AppKit)
@Test func appleOnly() {}
#elseif os(WASI)
@Test func wasiOnly() {}
#else
@Test func otherwise() {}
#endif
@Suite struct Nested {
    @Test func inSuite() {}
}
'''})
        macos = test_inventory.inventory('macos', self.root)
        self.assertEqual(macos, {'ProbeTests.plain()': False, 'ProbeTests.displayed()': False,
            'ProbeTests.values(value:)': True, 'ProbeTests.pairs(_:b:)': True,
            'ProbeTests.appleOnly()': False, 'ProbeTests.inSuite()': False})
        self.assertIn('ProbeTests.otherwise()', test_inventory.inventory('linux', self.root))
        self.assertIn('ProbeTests.wasiOnly()', test_inventory.inventory('wasi', self.root))
        self.assertEqual(test_inventory.platform_counts('linux', self.root), {'ProbeTests': 6})

    def test_inventory_rejects_unknown_conditions_and_duplicates(self):
        self.write_tests('ProbeTests', {'A.swift': '#if canImport(Unknown)\n@Test func a() {}\n#endif\n'})
        with self.assertRaisesRegex(ValueError, 'Unknown build condition'):
            test_inventory.inventory('linux', self.root)
        self.write_tests('ProbeTests', {'A.swift': '@Test func a() {}\n', 'B.swift': '@Test func a() {}\n'})
        with self.assertRaisesRegex(ValueError, 'Duplicate'):
            test_inventory.inventory('linux', self.root)
        self.write_tests('ProbeTests', {'B.swift': '#if os(Linux)\n@Test func b() {}\n'})
        with self.assertRaisesRegex(ValueError, 'Unbalanced'):
            test_inventory.inventory('linux', self.root)

    def test_repository_inventory_covers_every_test_target(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        macos, linux, wasi = (test_inventory.platform_counts(p) for p in ('macos', 'linux', 'wasi'))
        targets = {d.name for d in test_inventory.test_targets(root)}
        self.assertEqual(set(macos), targets)
        self.assertTrue(all(macos[m] >= linux.get(m, 0) for m in macos))
        self.assertTrue(all(count > 0 for count in linux.values()))
        self.assertEqual(set(wasi), set(linux))

    def test_swift_test_events_must_match_the_source_inventory(self):
        self.write_tests('ProbeTests', {'A.swift': '''@Test func storeOne() {}
@Test func storeTwo() {}
@Test(arguments: [1]) func sharedThree(value: Int) {}
'''})
        names = ['ProbeTests.sharedThree(value:)', 'ProbeTests.storeOne()', 'ProbeTests.storeTwo()']
        events = dict(function_names=names, bundle_counts=[3], parameterized_functions={'sharedThree(value:)': 1})
        package = ['swift', 'test', '--package-path', str(self.root)]
        self.assertTrue(check_swift_tests(package, events, ''))
        self.assertTrue(check_result(package, 0, '', events)[0])
        self.assertFalse(check_result(package, 1, '', events)[0])
        self.assertFalse(check_result(package, 0, '', None)[0])
        for broken in [dict(events, function_names=names[1:]), dict(events, function_names=names + ['ProbeTests.extra()']),
                       dict(events, parameterized_functions={})]:
            self.assertFalse(check_swift_tests(package, broken, ''))
        filtered = package + ['--filter', 'store|shared']
        self.assertTrue(check_swift_tests(filtered, events, ''))
        self.assertFalse(check_swift_tests(filtered, dict(events, function_names=names[:2], parameterized_functions={'sharedThree(value:)': 1}), ''))
        self.assertFalse(check_swift_tests(package + ['--filter', 'store|renamedAway'], events, ''))
        self.assertFalse(check_swift_tests(package + ['--filter', 'nothing'], dict(events, function_names=[], parameterized_functions={}), ''))

    def test_harness_and_lane_selection_need_no_pinned_counts(self):
        harness = ['python3', '-B', 'Scripts/test_qualification_harness.py']
        self.assertTrue(check_result(harness, 0, 'HARNESS_TESTS passed cases=7')[0])
        for broken in ['HARNESS_TESTS passed cases=0', 'HARNESS_TESTS failed cases=7', '']:
            self.assertFalse(check_result(harness, 0, broken)[0])
        self.assertFalse(check_result(harness, 1, 'HARNESS_TESTS passed cases=7')[0])
        output = pathlib.Path(__file__).resolve().parents[1] / 'Artifacts/HarnessProbe'
        docs = commands('docs', output)
        for lane in LANES:
            self.assertTrue(commands(lane, output))
            if lane != 'docs':
                self.assertNotEqual(commands(lane, output), docs, lane)
        linux_full = commands('linux', output)
        self.assertEqual(sum('Scripts/qualify_dual_dsl.py' in c for c in linux_full), 1)
        self.assertFalse(any('Tools/MobileQualification' in c or 'Scripts/qualify_release_1_1.py' in c for c in linux_full))
        self.assertIn(['python3', '-B', 'Scripts/verify_html_assets.py'], commands('source-preflight', output))
        lifetime = ['python3', '-B', 'Scripts/qualify_schema_example_lifetime.py']
        marker = 'SCHEMA_EXAMPLES_CORPUS passed mode=owned scopes=128 values=6 exact=1'
        self.assertTrue(check_result(lifetime, 0, marker)[0])
        self.assertFalse(check_result(lifetime, 1, marker)[0])

    def test_checkout_identity_rejects_enclosing_git_and_accepts_own_checkout(self):
        self.assertIsNone(checkout_head(self.root))
        subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', 'init', '-q', str(self.root)], check=True)
        subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false', '-c', 'user.name=Harness', '-c', 'user.email=harness@example.invalid',
                        'commit', '--allow-empty', '-qm', 'owned fixture'], cwd=self.root, check=True)
        expected = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=self.root, text=True).strip()
        self.assertEqual(checkout_head(self.root), expected)
        nested = self.root / 'archive'; nested.mkdir()
        self.assertIsNone(checkout_head(nested))

    def test_ci_regenerates_stale_cli_identity_except_for_release_candidates(self):
        (self.root / 'Package.swift').write_text('// package fixture\n')
        source = self.root / 'Sources/JSONCLIEngine'; source.mkdir(parents=True)
        (source / 'CLIReleaseVersion.swift').write_text('let version = "2.0.0"\n')
        generated = source / 'CLIBuildIdentity.swift'; generated.write_text('stale\n')
        clean = {k: v for k, v in os.environ.items() if k not in ('GITHUB_REF', 'GITHUB_EVENT_NAME', 'SWIFT_JSON_RELEASE_CANDIDATE')}
        with patch.object(ci, 'ROOT', self.root), patch.object(ci, 'cli_identity', lambda: rendered(self.root)):
            for env in ({'GITHUB_REF': 'refs/tags/2.0.0'}, {'GITHUB_REF': 'refs/heads/release/1.13'},
                        {'GITHUB_EVENT_NAME': 'workflow_dispatch'}, {'SWIFT_JSON_RELEASE_CANDIDATE': '1'}):
                with patch.dict(os.environ, {**clean, **env}, clear=True), self.assertRaises(SystemExit):
                    ci.refresh_cli_identity()
                self.assertEqual(generated.read_text(), 'stale\n')
            with patch.dict(os.environ, {**clean, 'GITHUB_REF': 'refs/pull/7/merge', 'GITHUB_EVENT_NAME': 'pull_request'}, clear=True):
                self.assertEqual(ci.refresh_cli_identity(), 'regenerated')
                self.assertEqual(generated.read_text(), rendered(self.root))
                self.assertEqual(ci.refresh_cli_identity(), 'current')
            with patch.dict(os.environ, {**clean, 'GITHUB_REF': 'refs/tags/2.0.0'}, clear=True):
                self.assertEqual(ci.refresh_cli_identity(), 'current')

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

    def test_notarized_program_needs_a_developer_id_signature_and_an_accepted_submission(self):
        import tarfile
        scripts = pathlib.Path(__file__).resolve().parent
        signed = ('Authority=Developer ID Application: Example (ABCDE12345)\nflags=0x10000(runtime)\n'
                  'Timestamp=24 Dec 2026 at 10:00:00\nTeamIdentifier=ABCDE12345\n')
        name = 'swift-json-9.9.9-macos-arm64'
        cases = {
            'accepted': (signed, 'Accepted', None),
            'refused by Apple': (signed, 'Invalid', 'did not notarize the program: Invalid'),
            'ad hoc': ('Signature=adhoc\nTeamIdentifier=not set\n', 'Accepted', 'is not signed with'),
            'no timestamp': (signed.replace('Timestamp', 'Signed Time'), 'Accepted', 'lacks a secure timestamp'),
            'no hardened runtime': (signed.replace('(runtime)', '(none)'), 'Accepted', 'lacks a secure timestamp'),
        }
        for label, (details, status, failure) in cases.items():
            with self.subTest(label), tempfile.TemporaryDirectory() as directory:
                root = pathlib.Path(directory)
                program = root / name / 'bin/swift-json'
                program.parent.mkdir(parents=True)
                program.write_text('unsigned')
                (root / name / 'LICENSE').write_text('license')
                with tarfile.open(root / (name + '.tar.gz'), 'w:gz') as tar:
                    tar.add(root / name, name)
                tools = root / 'tools'
                tools.mkdir()
                (root / 'details').write_text(details)
                scripted = {
                    'codesign': 'case "$*" in *--display*) cat "$STATE/details" >&2;; *--sign*) for file; do :; done; '
                                'echo "$*" >"$STATE/arguments"; printf signed >"$file";; esac',
                    'ditto': 'for file; do :; done; echo zip >"$file"',
                    'xcrun': 'echo "$*" >>"$STATE/xcrun"; case "$*" in *submit*) '
                             'echo \'{"id":"submission-1","status":"%s"}\';; esac' % status,
                }
                for tool, script in scripted.items():
                    (tools / tool).write_text('#!/bin/sh\n' + script + '\n')
                    (tools / tool).chmod(0o755)
                run = subprocess.run(
                    ['python3', '-B', str(scripts / 'notarize_cli.py'), str(root / (name + '.tar.gz')), '--output', str(root / 'out')],
                    env={**os.environ, 'PATH': str(tools) + os.pathsep + os.environ['PATH'], 'STATE': str(root)},
                    capture_output=True, text=True)
                result = root / 'out' / (name + '.tar.gz')
                if failure:
                    self.assertNotEqual(run.returncode, 0)
                    self.assertIn(failure, run.stderr)
                    self.assertFalse(result.exists())
                    self.assertEqual('log submission-1' in (root / 'xcrun').read_text() if (root / 'xcrun').exists() else False,
                                     status == 'Invalid')
                    continue
                self.assertEqual(run.returncode, 0, run.stderr)
                self.assertIn('--options runtime --timestamp', (root / 'arguments').read_text())
                self.assertIn('--keychain-profile swift-json-notary --wait', (root / 'xcrun').read_text())
                with tarfile.open(result) as tar:
                    self.assertEqual(tar.getnames(), [name + '/LICENSE', name + '/bin/swift-json'])
                    self.assertEqual(tar.extractfile(name + '/bin/swift-json').read(), b'signed')
                    self.assertEqual(tar.getmember(name + '/bin/swift-json').mode, 0o755)
                self.assertTrue((root / 'out' / (name + '.tar.gz.sha256')).read_text().endswith('  ' + name + '.tar.gz\n'))


if __name__ == '__main__':
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(HarnessTests))
    # Every test method in this file must run; a misnamed or shadowed method fails here.
    declared = len(re.findall(r'^    def test_', pathlib.Path(__file__).read_text(), re.MULTILINE))
    passed = result.wasSuccessful() and result.testsRun == declared > 0
    print('HARNESS_TESTS '+('passed' if passed else 'failed')+' cases='+str(result.testsRun))
    raise SystemExit(0 if passed else 1)
