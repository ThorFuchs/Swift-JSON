#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the distributed public source inventory, contracts and links."""
import hashlib, json, pathlib, re, subprocess, sys
from archive_candidate import files
from verify_iregexp_unicode import verify as verify_iregexp_unicode

ROOT = pathlib.Path(__file__).resolve().parents[1]
PRIVATE = ('Documentation/Design/', 'Documentation/Execution/', 'Documentation/ReleasePreparation/', 'Documentation/Qualification/RC/', 'Reference/', 'Tools/SchemaComparison/', 'Tools/ScaffoldTests/')

JSONPATH_CTS_REVISION = '9c3681e0822c4ac3c806c5c9b07c3737bc7d82be'
JSONPATH_CTS_PINS = {
    'cts.json': 'ed4f05757b7dba771c6af37ccf2af7b34674ad2e',
    'cts.schema.json': 'c6915223b442c58f6f7331b7fccb87a9f527beec',
    'LICENSE': '212459f68f565a759bee3bd3e90132533fdbeb64',
    'NOTICE': '2c06ac0311666ce52fb3221abcd6433f6673e6d2',
}


def verify_jsonpath_cts(directory):
    manifest = json.loads((directory / 'manifest.json').read_text())
    if (manifest['schema_version'] != 1 or manifest['repository'] != 'jsonpath-standard/jsonpath-compliance-test-suite'
        or manifest['commit'] != JSONPATH_CTS_REVISION or manifest['license'] != 'BSD-2-Clause'
        or tuple(manifest[k] for k in ('expected_cases', 'invalid_selector_cases', 'evaluation_cases', 'alternative_result_cases')) != (753, 270, 483, 9)):
        raise ValueError('JSONPath CTS manifest pin or scope changed')
    records = manifest['files']
    if (len(records) != len(JSONPATH_CTS_PINS) or {e['path']: e['blob_sha'] for e in records} != JSONPATH_CTS_PINS
        or {p.name for p in directory.iterdir()} != set(JSONPATH_CTS_PINS) | {'manifest.json'}):
        raise ValueError('JSONPath CTS file inventory or blob pin changed')
    for entry in records:
        path = directory / entry['path']
        if path.is_symlink() or not path.is_file():
            raise ValueError('JSONPath CTS missing regular file: ' + path.name)
        data = path.read_bytes()
        blob = hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest()
        if (len(data) != entry['bytes'] or blob != JSONPATH_CTS_PINS[path.name]
            or hashlib.sha256(data).hexdigest() != entry['sha256']):
            raise ValueError('JSONPath CTS byte identity changed: ' + path.name)
    # Shape/inventory check only. The Swift harness owns exact value semantics.
    cases = json.loads((directory / 'cts.json').read_bytes())['tests']
    if (len(cases) != 753 or len({t['name'] for t in cases}) != 753
        or sum(t.get('invalid_selector') is True for t in cases) != 270
        or sum('document' in t for t in cases) != 483 or sum('results' in t for t in cases) != 9):
        raise ValueError('JSONPath CTS case inventory changed')


def main():
    errors = []
    try:
        verify_iregexp_unicode(ROOT)
    except (OSError, ValueError, KeyError, TypeError, IndexError) as error:
        errors.append(str(error))
    try:
        verify_jsonpath_cts(ROOT / 'Tests/Fixtures/External/jsonpath')
    except (OSError, ValueError, KeyError, TypeError) as error:
        errors.append(str(error))
    digest_source = ROOT / 'Sources/JSON/Integrity/JSONSHA256Core.swift'
    digest_mirror = ROOT / 'Tools/Qualification/Sources/Qualification/JSONSHA256Core.swift'
    if digest_source.read_bytes() != digest_mirror.read_bytes():
        errors.append('Qualification digest mirror differs from the private source')
    selected = files()
    names = {p.relative_to(ROOT).as_posix() for p in selected}
    git = subprocess.run(['git', 'rev-parse', '--show-toplevel'], cwd=ROOT, capture_output=True, text=True)
    history_commits = None
    if git.returncode == 0 and pathlib.Path(git.stdout.strip()).resolve() == ROOT:
        tracked = set(subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')[:-1])
        for name in sorted(tracked - names):
            errors.append('Tracked file outside reviewed public distribution: ' + name)
        shallow = subprocess.check_output(['git', 'rev-parse', '--is-shallow-repository'], cwd=ROOT).decode().strip()
        if shallow != 'false':
            errors.append('Full Git history required for public privacy check')
        paths = subprocess.check_output(['git', 'log', 'HEAD', '--format=', '--name-only'], cwd=ROOT).decode().splitlines()
        for name in sorted(set(paths)):
            if name.startswith(PRIVATE) or name in {'CODEX_KICKOFF.md', 'START_HERE.md', 'ScaffoldInventory.json'}:
                errors.append('Private implementation input in reachable Git history: ' + name)
        history_commits = int(subprocess.check_output(['git', 'rev-list', '--count', 'HEAD'], cwd=ROOT))
    for name in names:
        if name.startswith(PRIVATE) or name in {'CODEX_KICKOFF.md', 'START_HERE.md', 'ScaffoldInventory.json'}:
            errors.append('Private implementation input in source distribution: ' + name)
    policy = json.loads((ROOT / 'Documentation/Architecture/ResourceProfiles.json').read_text())
    metrics = [dict(m, metric=m.get('metric', m.get('id'))) for group in ['core', 'schema', 'streaming', 'patch', 'enhancement_limits'] for m in policy[group]]
    if len(metrics) != 49 or len({m['metric'] for m in metrics}) != 49:
        errors.append('Expected 49 distinct resource metrics')
    for m in metrics:
        for profile in ['conservative', 'balanced', 'offline']:
            value = m[profile]
            if type(value) is not int or not 0 <= value < 2**64 - 1:
                errors.append('Nonfinite profile: ' + m['metric'])
    matrix = json.loads((ROOT / 'Documentation/Qualification/LimitsMatrix.json').read_text())
    if {m['metric'] for m in matrix['metrics']} != {m['metric'] for m in metrics}:
        errors.append('Cap ownership table differs from finite policy')
    for m in matrix['metrics']:
        if not m['accounting_sites'] or not m['boundary_test']:
            errors.append('Missing cap owner or behavior test: ' + m['metric'])
        for site in m['accounting_sites']:
            if site['path'] not in names:
                errors.append('Missing cap accounting source: ' + site['path'])
    patterns = [r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----', r'gh[pousr]_[A-Za-z0-9]{30,}', r'github_pat_[A-Za-z0-9_]{30,}', r'AKIA[A-Z0-9]{16}', r'/Users/' + r'thorfuchs/']
    for p in selected:
        name = p.relative_to(ROOT).as_posix()
        text = p.read_bytes().decode('utf-8', errors='replace')
        if any(re.search(pattern, text) for pattern in patterns):
            errors.append('Credential or personal path marker: ' + name)
        if p.suffix == '.swift' and ('SCAFFOLD_PENDING' in text or '#error(' in text):
            errors.append('Unimplemented source marker: ' + name)
        if p.suffix == '.md':
            for link in re.findall(r'\[[^\]]*\]\(([^)]+)\)', text):
                link = link.split('#')[0].strip('<>')
                if not link or re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', link):
                    continue
                target = (p.parent / link).resolve()
                try:
                    rel = target.relative_to(ROOT).as_posix()
                except ValueError:
                    errors.append('Link outside public checkout: ' + name)
                    continue
                if rel not in names and not any(n.startswith(rel.rstrip('/') + '/') for n in names):
                    errors.append('Missing public link: ' + name + ' -> ' + link)
    print(json.dumps({'schema_version': 1, 'status': 'failed' if errors else 'passed', 'public_files': len(names), 'reachable_history_commits_checked': history_commits, 'finite_metrics': len(metrics), 'profiles': 3, 'source_manifest_sha256': hashlib.sha256(''.join(hashlib.sha256(p.read_bytes()).hexdigest() + '  ' + p.relative_to(ROOT).as_posix() + '\n' for p in selected).encode()).hexdigest(), 'errors': errors}, indent=2))
    return 1 if errors else 0

if __name__ == '__main__':
    sys.exit(main())
