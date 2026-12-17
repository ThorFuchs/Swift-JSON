# SPDX-License-Identifier: Apache-2.0
"""Exact native store identities; premise checks and compiler cases stay separate."""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
VECTORS = json.loads((ROOT / 'Tests/JSONInspectionTests/StoreFixtures/VECTORS.json').read_text())['cases']

def check_store_vectors(log):
    """The native store vectors and runtime probes print one line each in a full run."""
    observed = re.findall(r'^STORE_VECTOR (D\d+) passed driver=(\S+) phase=(\S+) kind=(\S+)', log, re.M)
    expected = [(x['id'], x['execution_kind'], str(x['expected']['phase']), x['expected']['kind'])
                for x in VECTORS if x['execution_kind'] in ('native-build', 'strict-parser')]
    runtime = re.findall(r'^STORE_RUNTIME (R\d+) passed$', log, re.M)
    return sorted(observed) == sorted(expected) and sorted(runtime) == ['R%02d' % n for n in range(1, 11)]

def check_store_consumer(data):
    commands = data.get('commands', [])
    if data.get('status') != 'passed' or len(commands) != 26 or len({c['name'] for c in commands}) != 26:
        return False
    for c in commands:
        if not c.get('passed') or c.get('compiler_crash') is not False:
            return False
        expected = c.get('expected')
        if expected:
            if c.get('exit', 0) <= 0 or not any(expected.lower() in d.lower() for d in c.get('primary_diagnostics', [])):
                return False
        elif c.get('exit') != 0:
            return False
    results = data.get('vector_compiler_results', [])
    expected = {(i, c) for i in ('D051','D053','D069') for c in ('debug','release')}
    return len(results) == 6 and {(x['id'], x['configuration']) for x in results} == expected and all(
        x.get('passed') and x.get('driver') == 'profile-schema/compiler-negative' for x in results)
