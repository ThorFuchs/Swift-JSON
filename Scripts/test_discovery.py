# SPDX-License-Identifier: Apache-2.0
"""One exact discovery contract for native, safety and WASI qualification."""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DISCOVERY = json.loads((ROOT / 'Documentation/Qualification/TestDiscovery.json').read_text())
ROOT_COUNTS = DISCOVERY['portable_root_functions' if sys.platform == 'linux' else 'root_functions']
SHARED_COUNTS = DISCOVERY['portable_shared_state_functions' if sys.platform == 'linux' else 'shared_state_functions']
PARAMETER_INVOCATIONS = DISCOVERY['parameterized_invocations']

def check_root(log):
    counts = [int(n) for n in re.findall(r'Test run with (\d+) tests? in[^\n]*passed', log)]
    invocations = sum(int(n) for n in re.findall(r'with (\d+) test cases passed', log))
    return sorted(counts) == sorted(ROOT_COUNTS.values()) and invocations == PARAMETER_INVOCATIONS

RESTORED_FUNCTIONS = frozenset(json.loads(
    (ROOT / 'Documentation/Qualification/Release1.5.1/Restoration.json').read_text())['restored_function_names'])
if len(RESTORED_FUNCTIONS) != 126:
    raise ValueError('Changed pinned maintenance inventory')

def check_restored(events):
    return RESTORED_FUNCTIONS.issubset(events['function_names'])


def check_dxb(events, shared=False):
    expected = {name for name in DISCOVERY['dxb_function_ids'] if not shared or '.dxbShared' in name}
    actual = [name for name in events['function_names'] if '.dxb' in name]
    return len(actual) == len(expected) and set(actual) == expected


def check_dxc(events, shared=False):
    expected = {name for name in DISCOVERY['dxc_function_ids'] if not shared or '.dxcShared' in name}
    actual = [name for name in events['function_names'] if '.dxc' in name]
    return len(actual) == len(expected) and set(actual) == expected


def check_dxc0305(events, shared=False, cli_only=False):
    expected = {name for name in DISCOVERY['dxc0305_function_ids']
                if (not shared or '.dxWaveShared' in name) and (not cli_only or name.startswith('JSONCLITests.'))}
    actual = [name for name in events['function_names'] if '.dxWave' in name or '.cliDXWave' in name]
    return len(actual) == len(expected) and set(actual) == expected


def check_patch121(events, cli_only=False):
    expected = {name for name in DISCOVERY['patch121_function_ids']
                if not cli_only or name.startswith('JSONCLITests.')}
    actual = [name for name in events['function_names'] if '.patch121' in name or '.cliPatch121' in name]
    return len(actual) == len(expected) and set(actual) == expected


def check_wasi_patch121_functions(module, log):
    expected = [n.split('.', 1)[1] for n in DISCOVERY['patch121_function_ids'] if n.startswith(module + '.')]
    actual = re.findall(r'(?m)^.*?Test (patch121[A-Za-z0-9_]+\(\)) passed after [^\n]+$', log)
    return sorted(actual) == sorted(expected)


def wasi_dx_function_names(log):
    """The WASI runner prints completed non-parameterized DX functions."""
    return re.findall(r'(?m)^.*?Test ((?:dxb|dxc|dxWave|cliDXWave)[A-Za-z0-9_]+\(\)) passed after [^\n]+$', log)


def check_wasi_dx_functions(module, log):
    expected = [n.split('.', 1)[1]
                for key in ('dxb_function_ids', 'dxc_function_ids', 'dxc0305_function_ids')
                for n in DISCOVERY[key] if n.startswith(module + '.')]
    return sorted(wasi_dx_function_names(log)) == sorted(expected)
