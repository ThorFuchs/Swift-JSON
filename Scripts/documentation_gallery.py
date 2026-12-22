#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Run the documentation gallery against one source checkout and reject output drift.

The programs and inputs come from this checkout (the site tooling). The package they
use comes from --source, so the examples of a release site run against that release.
"""
import argparse
import difflib
import hashlib
import json
import pathlib
import re
import shlex
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
GALLERY = ROOT / 'Examples/Gallery'
DEPENDENCY = '.package(name: "Swift-JSON", path: "../..")'
VERSION_SOURCE = 'Sources/JSONCLIEngine/CLIReleaseVersion.swift'


def load(gallery=GALLERY):
    """Read the registry and require it to match the programs, inputs and outputs on disk."""
    registry = json.loads((gallery / 'Gallery.json').read_text())
    if set(registry) != {'schema_version', 'programs', 'commands'} or registry['schema_version'] != 1:
        raise ValueError('Unexpected gallery registry')
    targets = [p['target'] for p in registry['programs']]
    ids = targets + [c['id'] for c in registry['commands']]
    if len(set(ids)) != len(ids) or not targets or not registry['commands']:
        raise ValueError('Empty gallery or duplicate example')
    if {p.name for p in (gallery / 'Sources').iterdir()} != set(targets):
        raise ValueError('Gallery programs differ from the registry')
    if set(re.findall(r'^        program\("(\w+)"', (gallery / 'Package.swift').read_text(), re.M)) != set(targets):
        raise ValueError('Gallery manifest differs from the registry')
    if {p.stem for p in (gallery / 'Expected').glob('*.txt')} != set(ids):
        raise ValueError('Gallery expected outputs differ from the registry')
    inputs = {p.name for p in (gallery / 'Inputs').iterdir()}
    used = {name for p in registry['programs'] for name in p['inputs']}
    if used != inputs:
        raise ValueError('Gallery inputs differ from the registry: ' + ', '.join(sorted(used ^ inputs)))
    for program in registry['programs']:
        source = (gallery / 'Sources' / program['target'] / 'main.swift').read_text()
        if set(re.findall(r'"([\w.-]+\.(?:json|ndjson))"', source)) != set(program['inputs']):
            raise ValueError('Program reads other inputs than registered: ' + program['target'])
    return registry


def source_version(source):
    found = re.findall(r'^\s*package static let value = "([^"]+)"\s*$', (source / VERSION_SOURCE).read_text(), re.M)
    if len(found) != 1:
        raise ValueError('Missing or ambiguous source version')
    return found[0]


def expected(ident, version, gallery=GALLERY):
    """The reviewed output, or the one kept for an already released version."""
    released = gallery / 'Expected' / version / (ident + '.txt')
    return (released if released.is_file() else gallery / 'Expected' / (ident + '.txt')).read_text()


def compare(ident, actual, version, gallery=GALLERY):
    wanted = expected(ident, version, gallery)
    if actual != wanted:
        raise ValueError('Gallery output differs: ' + ident + '\n' + ''.join(difflib.unified_diff(
            wanted.splitlines(True), actual.splitlines(True), 'expected', 'observed')))


def execute(command, cwd):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=60)
    return result.returncode, result.stdout + result.stderr


def build(command, log, cwd):
    with log.open('w') as stream:
        if subprocess.run(command, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT, timeout=1500).returncode:
            raise ValueError('Gallery build failed: ' + ' '.join(command) + '\n' + log.read_text()[-4000:])


def bin_path(package):
    return pathlib.Path(subprocess.check_output(
        ['swift', 'build', '--package-path', str(package), '--show-bin-path'], text=True).strip())


def run(source, output, write=False):
    """Build and run every example against `source`; return the record the site renders."""
    registry, version = load() if not write else json.loads((GALLERY / 'Gallery.json').read_text()), source_version(source)
    output.mkdir(parents=True, exist_ok=True)
    package = output / 'package'
    scratch = package / '.build'
    for path in package.glob('*') if package.is_dir() else ():
        if path != scratch:
            shutil.rmtree(path) if path.is_dir() else path.unlink()
    shutil.copytree(GALLERY, package, dirs_exist_ok=True, ignore=shutil.ignore_patterns('.build', '.swiftpm'))
    manifest = (package / 'Package.swift').read_text()
    if manifest.count(DEPENDENCY) != 1:
        raise ValueError('The gallery must depend on the package by path')
    (package / 'Package.swift').write_text(manifest.replace(
        DEPENDENCY, f'.package(name: "Swift-JSON", path: {json.dumps(str(source))})'))
    build(['swift', 'build', '--package-path', str(package)], output / 'programs.log', source)
    build(['swift', 'build', '--package-path', str(source), '--product', 'swift-json'], output / 'cli.log', source)
    programs, cli = bin_path(package), bin_path(source) / 'swift-json'
    inputs = package / 'Inputs'
    record = {'schema_version': 1, 'status': 'passed', 'version': version, 'programs': {}, 'commands': [], 'inputs': {}}
    for program in registry['programs']:
        target = program['target']
        code, text = execute([str(programs / target)], inputs)
        if code:
            raise ValueError(f'Gallery program {target} exited with {code}:\n{text}')
        if write:
            (GALLERY / 'Expected' / (target + '.txt')).write_text(text)
        compare(target, text, version)
        source_text = (GALLERY / 'Sources' / target / 'main.swift').read_text()
        record['programs'][target] = {'source': source_text, 'output': text,
                                      'source_sha256': hashlib.sha256(source_text.encode()).hexdigest()}
    for command in registry['commands']:
        code, text = execute([str(cli)] + command['arguments'], inputs)
        if code != command['exit']:
            raise ValueError(f'{command["id"]} exited with {code}, expected {command["exit"]}:\n{text}')
        if write:
            (GALLERY / 'Expected' / (command['id'] + '.txt')).write_text(text)
        compare(command['id'], text, version)
        record['commands'].append({'id': command['id'], 'title': command['title'], 'exit': code, 'output': text,
                                   'command': shlex.join(['swift-json'] + command['arguments'])})
    for path in sorted((GALLERY / 'Inputs').iterdir()):
        if (inputs / path.name).read_bytes() != path.read_bytes():
            raise ValueError('An example changed its input: ' + path.name)
        record['inputs'][path.name] = path.read_text()
    load()
    (output / 'gallery.json').write_text(json.dumps(record, indent=2) + '\n')
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', default=str(ROOT), help='Checkout of the package to run against')
    parser.add_argument('--output', required=True, help='Build and result directory')
    parser.add_argument('--write', action='store_true', help='Replace the expected outputs; review the diff')
    args = parser.parse_args()
    try:
        record = run(pathlib.Path(args.source).resolve(), pathlib.Path(args.output).resolve(), args.write)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print('DOCUMENTATION_GALLERY failed: ' + str(error), file=sys.stderr)
        return 1
    print(f'DOCUMENTATION_GALLERY passed version={record["version"]} programs={len(record["programs"])} commands={len(record["commands"])}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
