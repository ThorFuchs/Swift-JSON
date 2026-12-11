#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Reproduce exact archive bytes outside Git; full native is the default."""
import argparse
import hashlib
import json
import pathlib
import os
import signal
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from archive_candidate import archive, files, verify

ROOT = pathlib.Path(__file__).resolve().parents[1]
NATIVE_TIMEOUT_SECONDS = 5000
CONSUMER_COMMANDS = [
    ['python3', '-B', 'Scripts/public_check.py'],
    ['python3', '-B', 'Scripts/generate_cli_identity.py', '--check'],
    ['swift', 'run', '-c', 'release', '--package-path', 'Examples/Consumer', 'Consumer'],
]
CONSUMER_MARKERS = (
    'JSONPATH_ARCHIVE_CONSUMER passed occurrences=3 exact_number=1 null=1',
    'SCHEMA_BUILDER_CUMULATIVE_BUDGET passed limit=150 minimum_payload_scans=200',
    'JSONHTML_PUBLIC_CONSUMER passed roots=1 exact_number=1 cumulative_refusal=1',
    'Consumer passed: exact values/Codable/Pointer, Patch/Merge Patch, schema documents/registry, streams/sink, reports and Sendable; immutable schema compilation/evaluation/output/inspection',
    'JSONHTML_INTERACTIVE_PUBLIC_CONSUMER passed exact_metadata=1 cumulative_refusal=1',
    'JSONHTML_ANNOTATION_PUBLIC_CONSUMER passed typed_targets=2 coherent_spans=2 replaced_spans=0',
    'ERGONOMICS_PUBLIC_CONSUMER passed guides=3',
    'DXB_PUBLIC_CONSUMER passed additions=11 legacy_references=3',
)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def archive_inputs(candidate):
    # verify() admits only regular, unique and manifest-covered entries.
    verify(candidate)
    with tarfile.open(candidate) as tar:
        manifest = tar.extractfile('Swift-JSON/MANIFEST.sha256').read().decode()
    return [{'path': name, 'sha256': sha} for sha, name in
            (line.split('  ', 1) for line in manifest.splitlines())]


def require_consumer_child(directory, inputs, run_id):
    child = json.loads((directory / 'receipt.json').read_text())
    manifest_hash = hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()
    if (child['lane'] != 'archive-consumer' or child['status'] != 'passed'
        or child['git_commit'] is not None or child['source_inputs_unchanged'] is not True
        or child['source_inputs'] != inputs or child['source_manifest_sha256'] != manifest_hash
        or child['github_run_id'] != run_id or child['environment']['status'] != 'passed'
        or len(child['commands']) != len(CONSUMER_COMMANDS)):
        raise ValueError('Missing source-bound Git-free consumer receipt')
    logs = []
    for index, (entry, expected) in enumerate(zip(child['commands'], CONSUMER_COMMANDS)):
        name = 'command-%02d.log' % index
        log = directory / name
        if (entry['command'] != expected or entry['exit_code'] != 0 or entry['status'] != 'passed'
            or entry['log'] != '.build/ci/archive-consumer/' + name
            or entry['log_sha256'] != digest(log)):
            raise ValueError('Missing or inconsistent consumer command evidence: ' + name)
        logs.append(log.read_text())
    inventory = json.loads(logs[0])
    if (inventory['status'] != 'passed' or inventory['public_files'] != len(inputs)
        or inventory['reachable_history_commits_checked'] is not None
        or inventory['finite_metrics'] != 49 or inventory['errors']):
        raise ValueError('Missing Git-free public inventory evidence')
    if 'CLI_IDENTITY passed source_manifest=Package.swift+Sources-without-docc git_required=false' not in logs[1].splitlines():
        raise ValueError('Missing generated CLI identity evidence')
    if any(logs[2].splitlines().count(marker) != 1 for marker in CONSUMER_MARKERS):
        raise ValueError('Missing or duplicate public consumer completion marker')
    return child


def validate_consumer_reproduction(output, inputs, run_id):
    receipt = json.loads((output / 'reproduction.json').read_text())
    candidate = output / 'candidate.tar.gz'
    child_path = output / 'archive-consumer' / 'receipt.json'
    if (receipt['status'] != 'passed' or receipt['scope_id'] != 'consumer'
        or receipt['child_lane'] != 'archive-consumer' or 'native_receipt_sha256' in receipt
        or receipt['outside_git_verified'] is not True or receipt['byte_equal_rebuild'] is not True
        or receipt['byte_equal_extracted_rebuild'] is not True
        or receipt['archive_sha256'] != digest(candidate)
        or receipt['archive_bytes'] != candidate.stat().st_size
        or receipt['archive_entries'] != len(inputs) + 1 or archive_inputs(candidate) != inputs
        or receipt['consumer_receipt_sha256'] != digest(child_path)
        or receipt['consumer_commands'] != len(CONSUMER_COMMANDS) or len(receipt['commands']) != 1):
        raise ValueError('Missing exact archive-consumer reproduction evidence')
    invocation = receipt['commands'][0]
    if (invocation['command'] != [sys.executable, '-B', 'Scripts/ci.py', '--lane', 'archive-consumer']
        or invocation['exit_code'] != 0 or invocation['timed_out'] is not False
        or invocation['log'] != 'archive-consumer.log'
        or invocation['log_sha256'] != digest(output / 'archive-consumer.log')):
        raise ValueError('Missing successful extracted consumer execution')
    require_consumer_child(child_path.parent, inputs, run_id)
    return receipt


def run_native(command, cwd, stream, timeout):
    """Stop the native process group on timeout before cleaning its extraction."""
    process = subprocess.Popen(command, cwd=cwd, stdout=stream,
                               stderr=subprocess.STDOUT, start_new_session=True)
    try:
        return process.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True)
    parser.add_argument('--scope', choices=['full-native', 'consumer'], default='full-native')
    args = parser.parse_args()
    output = ROOT / args.output
    output.mkdir(parents=True, exist_ok=True)
    child_lane = 'native' if args.scope == 'full-native' else 'archive-consumer'
    receipt = dict(status='running', commands=[], scope_id=args.scope, child_lane=child_lane,
        scope='Full native lane from a Git-free extraction' if args.scope == 'full-native'
              else 'Scoped public consumer from a Git-free extraction; not full native reproduction')
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()

    def save():
        (output / 'reproduction.json').write_text(json.dumps(receipt, indent=2) + '\n')

    try:
        candidate = output / 'candidate.tar.gz'
        repeat = output / 'candidate.rebuild.tar.gz'
        archive(candidate, files(ROOT), root=ROOT)
        archive(repeat, files(ROOT), root=ROOT)
        receipt.update(archive_sha256=sha(candidate), archive_bytes=candidate.stat().st_size,
                       archive_entries=verify(candidate), byte_equal_rebuild=sha(candidate) == sha(repeat))
        if not receipt['byte_equal_rebuild']:
            raise ValueError('Source archive changed between constructions')
        repeat.unlink()
        with tempfile.TemporaryDirectory(prefix='swift-json-native-reproduction-') as temporary:
            temporary = pathlib.Path(temporary)
            with tarfile.open(candidate) as tar:
                for member in tar.getmembers():
                    # verify() already rejects links, traversal and duplicates.
                    path = temporary / member.name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(tar.extractfile(member).read())
                    path.chmod(member.mode)
            extracted = temporary / 'Swift-JSON'
            git = subprocess.run(['git', 'rev-parse', '--show-toplevel'], cwd=extracted,
                                 capture_output=True, text=True)
            receipt['outside_git_verified'] = git.returncode != 0
            if not receipt['outside_git_verified']:
                raise ValueError('Extraction inherited a Git checkout')
            command = [sys.executable, '-B', 'Scripts/ci.py', '--lane', child_lane]
            log = output / (child_lane + '.log')
            start = time.monotonic()
            timed_out = False
            with log.open('w') as stream:
                try:
                    code = run_native(command, extracted, stream, timeout=NATIVE_TIMEOUT_SECONDS)
                except subprocess.TimeoutExpired:
                    code = None
                    timed_out = True
            receipt['commands'].append(dict(command=command, exit_code=code,
                timed_out=timed_out, seconds=time.monotonic() - start,
                log=log.name, log_sha256=sha(log)))
            if timed_out:
                # Preserve the primary failure even if copying partial evidence
                # or removing the temporary extraction subsequently fails.
                receipt.update(status='failed', error=f'Git-free {child_lane} lane exceeded the {NATIVE_TIMEOUT_SECONDS}-second limit')
                save()
            child = extracted / '.build/ci' / child_lane
            if child.is_dir():
                shutil.copytree(child, output / child_lane, dirs_exist_ok=True,
                    ignore=shutil.ignore_patterns('ModuleCache', '*.dylib', '*.o', '*.swiftmodule'))
            if timed_out:
                raise ValueError(receipt['error'])
            if code:
                raise ValueError('Git-free ' + child_lane + ' lane failed')
            # Read fresh extraction evidence, never a previous copied receipt.
            if args.scope == 'full-native':
                native = json.loads((child / 'receipt.json').read_text())
                if (native['lane'] != 'native' or native['status'] != 'passed'
                    or native['git_commit'] is not None or not native['source_inputs_unchanged']):
                    raise ValueError('Git-free native provenance or execution failed')
                for name in ['ownership.json', 'reader.json']:
                    probe = json.loads((child / name).read_text())
                    if probe['status'] != 'passed' or probe['git_head'] is not None:
                        raise ValueError('Probe borrowed Git identity: ' + name)
            else:
                require_consumer_child(child, archive_inputs(candidate), os.environ.get('GITHUB_RUN_ID'))
            rebuilt = output / 'candidate.extracted-rebuild.tar.gz'
            archive(rebuilt, files(extracted), root=extracted)
            receipt['byte_equal_extracted_rebuild'] = sha(rebuilt) == receipt['archive_sha256']
            if not receipt['byte_equal_extracted_rebuild']:
                raise ValueError('Extracted execution changed source')
            rebuilt.unlink()
            if args.scope == 'full-native':
                receipt['native_commands'] = len(native['commands'])
                receipt['native_receipt_sha256'] = sha(output / 'native/receipt.json')
            else:
                receipt['consumer_commands'] = len(CONSUMER_COMMANDS)
                receipt['consumer_receipt_sha256'] = sha(output / 'archive-consumer/receipt.json')
        receipt['status'] = 'passed'
    except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, subprocess.SubprocessError) as error:
        if 'error' in receipt and receipt['error'] != str(error):
            receipt['followup_error'] = str(error)
        else:
            receipt.update(status='failed', error=str(error))
    save()
    print(json.dumps(receipt, indent=2))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
