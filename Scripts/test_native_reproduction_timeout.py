#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise Git-free reproduction process completion and timeout handling."""
import pathlib
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import qualify_native_reproduction as reproduction
from qualify_native_reproduction import run_native


class NativeReproductionTimeoutTests(unittest.TestCase):
    def test_preserves_success_and_failure_exit_codes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            with (root / 'log').open('w') as stream:
                for code in (0, 7):
                    self.assertEqual(run_native([sys.executable, '-c', f'raise SystemExit({code})'],
                                                root, stream, 5), code)

    def test_timeout_stops_a_child_before_it_writes(self):
        import os
        import signal

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            marker = root / 'late-write'
            ready = root / 'child-ready'
            release = root / 'release-child'
            child = ('import pathlib,sys,time; pathlib.Path(sys.argv[1]).write_text("ready"); '
                     'deadline = time.monotonic() + 15; '
                     'exec("while not pathlib.Path(sys.argv[3]).exists():\\n if time.monotonic() > deadline: raise SystemExit(3)\\n time.sleep(.02)"); '
                     'pathlib.Path(sys.argv[2]).write_text("late")')
            parent = ('import subprocess,sys,time; '
                      'subprocess.Popen([sys.executable,"-c",sys.argv[1],sys.argv[2],sys.argv[3],sys.argv[4]]); '
                      'time.sleep(30)')
            real_popen = subprocess.Popen

            def wait_for_child(*args, **kwargs):
                process = real_popen(*args, **kwargs)
                deadline = time.monotonic() + 10
                while not ready.exists() and process.poll() is None and time.monotonic() < deadline:
                    time.sleep(.02)
                if not ready.exists():
                    if process.poll() is None:
                        os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
                    self.fail('child failed to reach the timeout rendezvous')
                return process

            # Begin the one-second timeout only after the actual child is alive.
            # The child can write only after the test releases it after timeout.
            with (root / 'log').open('w') as stream, patch.object(reproduction.subprocess, 'Popen', side_effect=wait_for_child):
                with self.assertRaises(subprocess.TimeoutExpired):
                    run_native([sys.executable, '-c', parent, child, str(ready), str(marker), str(release)],
                               root, stream, 1)
            self.assertTrue(ready.exists(), 'child must start before the timeout')
            release.touch()
            time.sleep(2.6)
            self.assertFalse(marker.exists())

    def test_timeout_remains_primary_when_partial_evidence_copy_fails(self):
        import io
        import json
        import tarfile
        from contextlib import redirect_stdout

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            data = io.BytesIO()
            with tarfile.open(fileobj=data, mode='w:gz') as archive:
                member = tarfile.TarInfo('Swift-JSON/input')
                member.size = 1
                archive.addfile(member, io.BytesIO(b'x'))

            def make_archive(path, _files, root=None):
                path.write_bytes(data.getvalue())

            def timeout(_command, cwd, _stream, timeout):
                (cwd / '.build/ci/native').mkdir(parents=True)
                raise subprocess.TimeoutExpired('native', timeout)

            with patch.object(reproduction, 'ROOT', root), \
                 patch.object(reproduction, 'files', return_value=[]), \
                 patch.object(reproduction, 'archive', side_effect=make_archive), \
                 patch.object(reproduction, 'verify', return_value=1), \
                 patch.object(reproduction, 'run_native', side_effect=timeout), \
                 patch.object(reproduction.shutil, 'copytree', side_effect=OSError('copy failed')), \
                 patch.object(sys, 'argv', ['reproduction', '--output', 'out']), \
                 redirect_stdout(io.StringIO()):
                self.assertEqual(reproduction.main(), 1)
            receipt = json.loads((root / 'out/reproduction.json').read_text())
            self.assertEqual(receipt['status'], 'failed')
            self.assertIn(f'{reproduction.NATIVE_TIMEOUT_SECONDS}-second limit', receipt['error'])
            self.assertEqual(receipt['followup_error'], 'copy failed')
            self.assertTrue(receipt['commands'][0]['timed_out'])


class ScopedReproductionTests(unittest.TestCase):
    def test_scoped_reproduction_and_receipt_reject_wrong_scope_and_missing_evidence(self):
        import contextlib
        import copy
        import hashlib
        import io
        import json
        import os
        import tarfile

        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / 'Package.swift').write_text('// synthetic archive fixture\n')
            inputs = [{'path': 'Package.swift', 'sha256': reproduction.digest(root / 'Package.swift')}]
            run_id = 'fixture-run'
            observed = []

            def fixture_child(command, cwd, stream, timeout):
                # Simulate the child execution ONLY in this harness. This is not Swift evidence.
                observed.append(command)
                self.assertEqual(command[-1], 'archive-consumer')
                self.assertEqual(reproduction.digest(cwd / 'Package.swift'), inputs[0]['sha256'])
                self.assertFalse((cwd / '.git').exists())
                child = cwd / '.build/ci/archive-consumer'
                child.mkdir(parents=True)
                logs = [json.dumps(dict(status='passed', public_files=1, reachable_history_commits_checked=None,
                                        finite_metrics=49, errors=[])),
                        'CLI_IDENTITY passed source_manifest=Package.swift+Sources-without-docc git_required=false\n',
                        '\n'.join(reproduction.CONSUMER_MARKERS) + '\n']
                entries = []
                for index, (cmd, log) in enumerate(zip(reproduction.CONSUMER_COMMANDS, logs)):
                    name = 'command-%02d.log' % index
                    path = child / name; path.write_text(log)
                    entries.append(dict(command=cmd, exit_code=0, status='passed',
                        log='.build/ci/archive-consumer/' + name, log_sha256=reproduction.digest(path)))
                receipt = dict(lane='archive-consumer', status='passed', git_commit=None,
                    source_inputs_unchanged=True, source_inputs=inputs,
                    source_manifest_sha256=hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest(),
                    github_run_id=run_id, environment=dict(status='passed'), commands=entries)
                (child / 'receipt.json').write_text(json.dumps(receipt))
                stream.write('synthetic harness subprocess receipt\n')
                return 0

            with patch.object(reproduction, 'ROOT', root), \
                 patch.object(reproduction, 'run_native', side_effect=fixture_child), \
                 patch.dict(os.environ, {'GITHUB_RUN_ID': run_id}), \
                 patch.object(sys, 'argv', ['reproduction', '--scope', 'consumer', '--output', 'out']), \
                 contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(reproduction.main(), 0)
            out = root / 'out'
            self.assertEqual(len(observed), 1)
            self.assertEqual(reproduction.validate_consumer_reproduction(out, inputs, run_id)['scope_id'], 'consumer')
            outer_path = out / 'reproduction.json'; outer_bytes = outer_path.read_bytes()
            child_path = out / 'archive-consumer/receipt.json'; child_bytes = child_path.read_bytes()
            consumer_log = out / 'archive-consumer/command-02.log'; log_bytes = consumer_log.read_bytes()
            candidate = out / 'candidate.tar.gz'; archive_bytes = candidate.read_bytes()

            for key, value in [('scope_id', 'full-native'), ('child_lane', 'native'),
                               ('outside_git_verified', False), ('byte_equal_rebuild', False),
                               ('byte_equal_extracted_rebuild', False), ('consumer_commands', 0),
                               ('archive_entries', 1), ('archive_sha256', 'wrong'), ('commands', [])]:
                with self.subTest(outer_field=key):
                    altered = json.loads(outer_bytes); altered[key] = value
                    outer_path.write_text(json.dumps(altered))
                    with self.assertRaises(ValueError):
                        reproduction.validate_consumer_reproduction(out, inputs, run_id)
            outer_path.write_bytes(outer_bytes)
            with self.assertRaises(ValueError):
                reproduction.validate_consumer_reproduction(out, inputs, 'other-run')
            with self.assertRaises(ValueError):
                reproduction.validate_consumer_reproduction(out, [dict(inputs[0], sha256='wrong')], run_id)
            for key, value in [('lane', 'native'), ('git_commit', 'not-null'), ('status', 'failed'),
                               ('source_inputs_unchanged', False), ('source_inputs', []), ('commands', [])]:
                with self.subTest(child_field=key):
                    altered = json.loads(child_bytes); altered[key] = value
                    child_path.write_text(json.dumps(altered))
                    outer = json.loads(outer_bytes); outer['consumer_receipt_sha256'] = reproduction.digest(child_path)
                    outer_path.write_text(json.dumps(outer))
                    with self.assertRaises(ValueError):
                        reproduction.validate_consumer_reproduction(out, inputs, run_id)
            outer_path.write_bytes(outer_bytes); child_path.write_bytes(child_bytes)
            consumer_log.write_bytes(log_bytes + b'tampered\n')
            with self.assertRaises(ValueError):
                reproduction.validate_consumer_reproduction(out, inputs, run_id)
            # Even consistent rehashing cannot substitute for an actual completion marker.
            consumer_log.write_text('Consumer started but never completed\n')
            child = json.loads(child_bytes); child['commands'][2]['log_sha256'] = reproduction.digest(consumer_log)
            child_path.write_text(json.dumps(child)); outer = json.loads(outer_bytes)
            outer['consumer_receipt_sha256'] = reproduction.digest(child_path); outer_path.write_text(json.dumps(outer))
            with self.assertRaises(ValueError):
                reproduction.validate_consumer_reproduction(out, inputs, run_id)
            outer_path.write_bytes(outer_bytes); child_path.write_bytes(child_bytes); consumer_log.write_bytes(log_bytes)
            candidate.write_bytes(archive_bytes + b'tamper')
            with self.assertRaises(ValueError):
                reproduction.validate_consumer_reproduction(out, inputs, run_id)
            candidate.write_bytes(archive_bytes)
            self.assertEqual(reproduction.validate_consumer_reproduction(out, inputs, run_id)['status'], 'passed')


if __name__ == '__main__':
    unittest.main(verbosity=2)
