#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the documentation site of the latest stable release from its tag.

The library source, DocC catalogs and developer guide come from the tagged commit. The
page design, gallery programs and these scripts come from this checkout, and the build
records both commits. With --candidate the same steps build this checkout instead, as a
labeled preview. Outside the supported Mac the result is a local preview that the
publish job refuses.
"""
import argparse
import hashlib
import json
import pathlib
import platform
import shutil
import subprocess
import sys
import tarfile

import build_documentation_site as site_builder
import documentation_gallery
import documentation_pages
import documentation_release
from preflight import collect

ROOT = pathlib.Path(__file__).resolve().parents[1]
CATALOG = """import json, sys
sys.path.insert(0, 'Scripts')
import developer_guide, documentation_catalog
print(json.dumps({'products': documentation_catalog.PRODUCTS, 'support': documentation_catalog.SUPPORT_MODULES,
                  'tasks': developer_guide.check()}))"""


def run(command, log, cwd, timeout=900):
    with log.open('w') as stream:
        code = subprocess.run(command, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT, timeout=timeout).returncode
    if code:
        raise ValueError(f'{" ".join(command[:3])} failed; see {log.name}\n' + log.read_text()[-3000:])
    return {'command': [arg.replace(str(cwd), '<source>').replace(str(ROOT), '.') for arg in command],
            'log': log.name, 'log_sha256': hashlib.sha256(log.read_bytes()).hexdigest()}


def git(*arguments):
    return subprocess.run(['git', *arguments], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()


def tagged_source(tag, commit, destination):
    """Write the tree of the release tag, which must name the commit observed on GitHub."""
    local = git('rev-parse', '--verify', f'refs/tags/{tag}^{{commit}}')
    if local != commit:
        raise ValueError(f'Local tag {tag} is {local}, GitHub has {commit}')
    # Keep compiled objects of the same commit; anything else in the folder is stale.
    marker = destination / '.build/documented-commit'
    if destination.exists() and not (marker.is_file() and marker.read_text() == commit):
        shutil.rmtree(destination)
    if not destination.exists():
        destination.mkdir(parents=True)
        archive = destination.parent / (destination.name + '.tar')
        git('archive', '--format=tar', '-o', str(archive), commit)
        with tarfile.open(archive) as tar:
            tar.extractall(destination, filter='data')
        archive.unlink()
        marker.parent.mkdir()
        marker.write_text(commit)


def compile_catalogs(source, output, names, commit, docc, receipt):
    """Extract the public symbol graphs and compile every catalog with warnings as errors."""
    if shutil.which('swift') is None:
        raise ValueError('Swift is not on PATH')
    receipt['symbol_graph'] = run(['swift', 'package', 'dump-symbol-graph', '--minimum-access-level', 'public'],
                                  output / 'symbol-graph.log', source)
    graphs = source / '.build/out/symbolgraph'
    if not graphs.is_dir():
        graphs = next(source.glob('.build/*/symbolgraph'))
    receipt['catalogs'] = []
    for name in names:
        selected = output / 'symbols' / name
        shutil.rmtree(selected, ignore_errors=True)
        selected.mkdir(parents=True)
        for path in graphs.glob('*.symbols.json'):
            if json.loads(path.read_text())['module']['name'] == name:
                shutil.copy(path, selected)
        if not any(selected.iterdir()):
            raise ValueError('No symbol graph for ' + name)
        shutil.rmtree(output / (name + '.doccarchive'), ignore_errors=True)
        command = [*docc, 'convert', str(source / 'Sources' / name / 'Documentation.docc'),
                   '--additional-symbol-graph-dir', str(selected), '--output-dir', str(output / (name + '.doccarchive')),
                   '--fallback-bundle-identifier', 'org.swift-json.' + name, '--warnings-as-errors',
                   *documentation_pages.source_links(commit, source)]
        receipt['catalogs'].append(dict(run(command, output / (name + '.log'), source, 180), catalog=name))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--metadata', help='Snapshot from documentation_release.py --output')
    parser.add_argument('--commit', help='Snapshot from documentation_release.py --commit-output')
    parser.add_argument('--candidate', action='store_true', help='Build this checkout as a preview instead')
    parser.add_argument('--output', default='.build/handoff/pages/stable')
    parser.add_argument('--work', default='.build/documentation-release', help='Release source and build products')
    args = parser.parse_args()
    output, work = (ROOT / args.output).resolve(), (ROOT / args.work).resolve()
    output.mkdir(parents=True, exist_ok=True)
    channel = 'development' if args.candidate else 'stable'
    receipt = {'schema_version': 1, 'status': 'failed', 'site_url': site_builder.SITE_URL, 'channel': channel,
               'environment': collect(), 'transforms': []}
    try:
        release = documentation_release.load_metadata(args.metadata) if args.metadata else None
        receipt['latest_release'] = release
        if args.candidate:
            source, commit = ROOT, site_builder.source_commit()
        else:
            if not args.metadata or not args.commit:
                raise ValueError('A stable build needs --metadata and --commit')
            commit = documentation_release.load_commit(args.commit, release['tag'])
            # SwiftPM derives the package identity from the folder name.
            source = work / 'Swift-JSON'
            tagged_source(release['tag'], commit, source)
        receipt['source_commit'], receipt['tooling_commit'] = commit, site_builder.source_commit()
        version = documentation_gallery.source_version(source)
        catalog = json.loads(subprocess.run([sys.executable, '-B', '-c', CATALOG], cwd=source, capture_output=True,
                                            text=True, check=True, timeout=60).stdout)
        products, support = tuple(catalog['products']), tuple(catalog['support'])
        docc = ('xcrun', 'docc') if platform.system() == 'Darwin' else ('docc',)
        build = documentation_pages.Build(channel, version, commit, release)
        catalogs = output / 'docc'
        catalogs.mkdir(exist_ok=True)
        compile_catalogs(source, catalogs, products + support, commit, docc, receipt)
        build.gallery = documentation_gallery.run(source, output / 'gallery')
        site_builder.assemble(output, catalogs, build, products=products, support=support,
                              environment=receipt['environment'], tasks=catalog['tasks'],
                              kit=site_builder.developer_kit(source), docc=docc, receipt=receipt,
                              info={'qualified': receipt['environment']['status'] == 'passed'})
        receipt['status'] = 'passed'
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        receipt['error'] = str(error)
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    summary = {key: receipt.get(key) for key in ('status', 'error', 'channel', 'source_commit', 'tooling_commit',
                                                 'static_routes', 'local_links_verified', 'source_links_verified', 'site_files')}
    print('DOCUMENTATION_RELEASE_SITE ' + json.dumps(summary, indent=2))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
