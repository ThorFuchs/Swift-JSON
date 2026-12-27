#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Runs swift-json the way scripts, CI jobs and agents do.

Workflows chain several commands through files and pipes. The contract checks come from
`swift-json capabilities --json`, so a new command or option is covered without a change
here. The comparisons need `jq` and are recorded as skipped where it is missing.
"""
import argparse
import json
import os
import pathlib
import shutil
import signal
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
RECORDS = b'''{"id":1,"email":"ada@example.com","tags":["a","b"],"price":19.90}
{"id":2,"email":"bob@example.com","tags":[],"price":5}
{"id":9007199254740993,"email":"eve@example.com","tags":["c"],"price":0.1,"note":null}
'''
# Filters whose results jq and swift-json have to agree on.
FILTERS = [
    '.', '.[0].email', 'map(.id)', 'map(select(.tags | length > 0) | .email)', '[.[].tags[]] | sort',
    'map({id, count: (.tags | length)})', 'group_by(.tags | length) | map(length)', 'map(has("note"))',
    '.[2].note // "none"', '.[0] | keys', '[.[] | .email | split("@")[0]] | join(",")',
    'reduce .[] as $r (0; . + ($r.tags | length))', 'map(del(.tags)) | first | keys', '[paths] | length',
]


class Qualification:
    def __init__(self, binary, directory):
        self.binary, self.directory, self.rows = str(binary), directory, []

    def run(self, *arguments, data=b''):
        return subprocess.run([self.binary, *arguments], input=data, capture_output=True, timeout=60, cwd=self.directory)

    def write(self, name, data):
        (self.directory / name).write_bytes(data)
        return name

    def record(self, name, passed, detail=''):
        self.rows.append({'id': name, 'status': 'passed' if passed else 'failed', 'detail': '' if passed else str(detail)[:600]})
        if not passed:
            print('FAILED', name, str(detail)[:600], flush=True)

    def skip(self, name, reason):
        self.rows.append({'id': name, 'status': 'skipped', 'detail': reason})

    def expect(self, name, result, status=0, output=None, check=None):
        passed = result.returncode == status and (output is None or result.stdout == output)
        self.record(name, passed and (check is None or bool(check(result))), (result.returncode, result.stdout, result.stderr))
        return result.stdout


def workflows(q):
    records = q.write('records.ndjson', RECORDS)
    # Describe existing data, then hold new data to the description.
    schema = q.expect('infer-schema', q.run('schema', 'infer', '--framing', 'ndjson', '--strict', '--formats', records))
    q.write('schema.json', schema)
    q.expect('check-inferred-schema', q.run('schema', 'check', 'schema.json'))
    for index, line in enumerate(RECORDS.splitlines()):
        q.expect(f'record-{index}-matches-its-schema', q.run('validate', '--schema', 'schema.json', data=line))
    q.expect('changed-record-is-refused', q.run('validate', '--schema', 'schema.json', data=b'{"id":"1","email":"x","tags":[],"price":5}'), 1,
             check=lambda r: json.loads(r.stdout)['issues'][0]['instanceLocation'] == '/id')
    types = q.expect('types-from-inferred-schema', q.run('types', '--from-schema', '--root-name', 'Record', 'schema.json'))
    q.record('types-name-the-members', b'struct Record' in types and b'email' in types, types)
    # A made-up value has to pass the schema that it was made for.
    made = '{"type":"object","properties":{"id":{"type":"integer","minimum":5},"kind":{"enum":["a","b"]}},"required":["id","kind"],"additionalProperties":false}'
    q.write('made.json', made.encode())
    for seed in ['0', '7']:
        example = q.expect(f'example-seed-{seed}', q.run('schema', 'example', '--seed', seed, 'made.json'))
        q.expect(f'example-seed-{seed}-is-valid', q.run('validate', '--schema', 'made.json', data=example))
        q.expect(f'example-seed-{seed}-repeats', q.run('schema', 'example', '--seed', seed, 'made.json'), output=example)
    q.expect('fragment-for-a-provider', q.run('schema', 'provider', 'mcp-tool', '--name', 'make', 'made.json'),
             check=lambda r: json.loads(r.stdout)['inputSchema'] == json.loads(made))
    # Changes: compute, apply, compare.
    before, after = b'{"items":[{"id":1,"n":1},{"id":2,"n":2}],"x":9007199254740993}', b'{"items":[{"id":2,"n":3},{"id":1,"n":1}],"x":9007199254740993,"y":true}'
    q.write('before.json', before), q.write('after.json', after)
    for name, options, patch in [('position', [], []), ('match-key', ['--match-key', 'id'], []), ('merge', ['--merge'], ['--merge'])]:
        q.write('change.json', q.expect(f'diff-{name}', q.run('diff', *options, 'before.json', 'after.json')))
        q.write('patched.json', q.expect(f'patch-{name}', q.run('patch', '--patch', 'change.json', *patch, 'before.json')))
        q.expect(f'patch-{name}-gives-the-target', q.run('diff', '--check', 'patched.json', 'after.json'))
    q.expect('diff-check-stops-a-script', q.run('diff', '--check', 'before.json', 'after.json'), 1)
    # Real pipes between processes keep every digit.
    producer = subprocess.Popen([q.binary, 'stream', 'cat', '--framing', 'ndjson', '--number-style', 'preserved', records], stdout=subprocess.PIPE, cwd=q.directory)
    consumer = subprocess.run([q.binary, 'query', '--compact', '[.id, .price]'], stdin=producer.stdout, capture_output=True, timeout=60)
    producer.stdout.close()
    q.record('pipe-keeps-digits', producer.wait(60) == 0 and consumer.returncode == 0
             and consumer.stdout == b'[1,19.90]\n[2,5]\n[9007199254740993,0.1]\n', (consumer.stdout, consumer.stderr))
    # A shell with pipefail sees the failure of a stage in the middle.
    script = '"$1" format --compact broken.json | "$1" query .id'
    q.write('broken.json', b'{"id":1')
    shell = subprocess.run(['bash', '-c', 'set -o pipefail; ' + script, 'sh', q.binary], capture_output=True, cwd=q.directory, timeout=60)
    q.record('pipefail-sees-the-failure', shell.returncode != 0 and not shell.stdout, (shell.returncode, shell.stdout, shell.stderr))


def one_diagnostic(result, statuses):
    """A failure: nothing on standard output, one JSON object on standard error, a declared status."""
    lines = result.stderr.splitlines()
    try:
        value = json.loads(lines[0]) if len(lines) == 1 else {}
    except ValueError:
        value = {}
    return not result.stdout and result.returncode in statuses and {'category', 'code'} <= set(value)


def contract(q):
    capabilities = json.loads(q.run('capabilities', '--json').stdout)
    failures = {row['status'] for row in capabilities['exitStatuses']} - {0}
    broken, nothing = q.write('broken.json', b'{"a":'), q.write('nothing.json', b'[]')
    for command in capabilities['commands']:
        name = command['name']
        q.expect(f'{name}-help', q.run(name, '--help'), check=lambda r: r.stdout.startswith(b'Usage: swift-json ' + name.encode()) and not r.stderr)
        result = q.run(name, '--diagnostics=json', '--no-such-option')
        q.record(f'{name}-unknown-option', result.returncode == 2 and one_diagnostic(result, {2}), (result.returncode, result.stderr))
        for option in command['options']:
            if option.get('value') != 'choice':
                continue
            result = q.run(name, '--diagnostics=json', option['name'] + '=no-such-choice')
            q.record(f'{name}{option["name"]}-unknown-choice', one_diagnostic(result, {2}), (result.returncode, result.stderr))
        for form in command['forms']:
            words, operands = form['words'], [o for o in form['operands'] if o['required'] or o['value'] == 'path']
            if not any(operand['value'] == 'path' for operand in operands):
                continue
            values = [broken if operand['value'] == 'path' else {'pointer': '/a', 'jsonpath': '$.a'}.get(name, '.') for operand in operands]
            needed = [part for option in form.get('options', command['options']) if option.get('required') for part in (option['name'], 'x')]
            if name == 'schema' and words[0] == 'provider' and not words[-1].endswith('-format') or words[-1:] == ['openai-format']:
                needed = ['--name', 'x']
            if name == 'patch':
                needed = ['--patch', nothing]
            result = q.run(name, '--diagnostics=json', *words, *needed, *values)
            q.record('-'.join([name, *words, 'malformed-input']), result.returncode == 5 and one_diagnostic(result, failures), (result.args[1:], result.returncode, result.stdout, result.stderr))
            result = q.run(name, '--diagnostics=json', *words, *needed, *['missing.json' if value == broken else value for value in values])
            q.record('-'.join([name, *words, 'missing-input']), result.returncode == 7 and one_diagnostic(result, failures), (result.args[1:], result.returncode, result.stdout, result.stderr))


def interruptions(q):
    many = q.write('many.ndjson', b'{"value":[1,2,3]}\n' * 200_000)
    array = q.write('array.json', b'[' + b','.join([b'{"value":[1,2,3]}'] * 200_000) + b']')
    commands = {
        'stream-cat': ['stream', 'cat', '--framing', 'ndjson', many], 'stream-array': ['stream', 'array', array],
        'query': ['query', '--compact', '.value', many], 'jsonpath': ['jsonpath', '$[*]', array], 'format': ['format', array],
    }
    for name, arguments in commands.items():
        command = [q.binary, arguments[0], '--limits', 'offline', '--diagnostics=json', *arguments[1:]]
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=q.directory)
        os.read(process.stdout.fileno(), 64)
        process.stdout.close()
        error = process.stderr.read()
        q.record(f'{name}-broken-pipe', process.wait(60) == 7 and json.loads(error)['category'] == 'io', (process.returncode, error))
        for signal_number in (signal.SIGINT, signal.SIGTERM):
            process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=q.directory)
            os.read(process.stdout.fileno(), 64)
            process.send_signal(signal_number)
            _, error = process.communicate(timeout=60)
            handled = process.returncode == 130 and json.loads(error)['category'] == 'cancelled'
            terminated = signal_number == signal.SIGTERM and process.returncode == -signal.SIGTERM
            q.record(f'{name}-{signal_number.name}', handled or terminated, (process.returncode, error))
    # An interrupted command leaves the old file and no temporary one.
    target = q.directory / 'kept.json'
    target.write_bytes(b'old')
    process = subprocess.Popen([q.binary, 'stream', '--limits', 'offline', 'cat', '--output', 'kept.json', '--overwrite'],
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=q.directory)
    process.stdin.write(b'{"value":1}\n' * 20_000)
    process.stdin.flush()
    process.send_signal(signal.SIGINT)
    process.communicate(timeout=60)
    q.record('interrupted-output-is-kept', process.returncode == 130 and target.read_bytes() == b'old' and not list(q.directory.glob('.swift-json-*')), process.returncode)


def comparisons(q):
    jq = shutil.which('jq')
    q.write('compare.json', json.dumps([json.loads(line) | {'id': index} for index, line in enumerate(RECORDS.splitlines())]).encode())
    for index, text in enumerate(FILTERS):
        if jq is None:
            q.skip(f'jq-{index}', 'jq is not installed')
            continue
        reference = subprocess.run([jq, '-c', '-S', text, 'compare.json'], capture_output=True, cwd=q.directory, timeout=60)
        result = q.run('query', '--compact', '--sort-keys', text, 'compare.json')
        same = reference.returncode == result.returncode == 0 and \
            [json.loads(line) for line in reference.stdout.splitlines()] == [json.loads(line) for line in result.stdout.splitlines()]
        q.record(f'jq-{index}', same, (text, reference.stdout, result.returncode, result.stdout, result.stderr))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', required=True)
    parser.add_argument('--output', required=True)
    arguments = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='swift-json-workflows-') as directory:
        q = Qualification((ROOT / arguments.binary).resolve(), pathlib.Path(directory))
        for part in (workflows, contract, interruptions, comparisons):
            part(q)
    count = {status: sum(row['status'] == status for row in q.rows) for status in ('passed', 'failed', 'skipped')}
    receipt = {'schema_version': 1, 'status': 'failed' if count['failed'] else 'passed', 'observed': len(q.rows), **count}
    output = ROOT / arguments.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt | {'cases': q.rows}, indent=2) + '\n')
    print(json.dumps(receipt))
    return 1 if count['failed'] else 0


if __name__ == '__main__':
    raise SystemExit(main())
