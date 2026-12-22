#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build and qualify native DocC catalogs, authored API comments and executable README examples."""
import hashlib
import gzip
import io
import json
import pathlib
import shutil
import subprocess
import sys
import tarfile

import documentation_catalog
import documentation_pages
import public_api
import schema_example_documentation
from build_documentation_site import source_commit
from preflight import collect

ROOT = pathlib.Path(__file__).resolve().parents[1]


def run(command, log, timeout):
    with log.open('w') as stream:
        result = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT, timeout=timeout)
    return {'command': [arg.replace(str(ROOT), '.') for arg in command],
            'exit_code': result.returncode, 'log': str(log.relative_to(ROOT)),
            'log_sha256': hashlib.sha256(log.read_bytes()).hexdigest()}


def package_catalogs(output):
    """Preserve native DocC filenames inside an artifact with a portable outer name."""
    records = []
    for product in documentation_catalog.CATALOGS:
        catalog = output / (product + '.doccarchive')
        paths = sorted(catalog.rglob('*'))
        if not any(p.is_file() for p in paths):
            raise ValueError('Empty compiled DocC catalog: ' + product)
        for path in paths:
            if path.is_symlink():
                raise ValueError('Unexpected symlink in DocC catalog')
            if path.is_file():
                records.append((path.relative_to(output).as_posix(), path.read_bytes()))
    archive = output / 'compiled-catalogs.tar.gz'
    manifest = output / 'compiled-catalogs.MANIFEST.sha256'
    manifest.write_text(''.join(hashlib.sha256(data).hexdigest() + '  ' + name + '\n' for name, data in records))
    with archive.open('wb') as stream:
        with gzip.GzipFile(fileobj=stream, mode='wb', filename='', mtime=0, compresslevel=9) as compressed:
            with tarfile.open(fileobj=compressed, mode='w', format=tarfile.GNU_FORMAT) as tar:
                for name, data in records:
                    info = tarfile.TarInfo(name)
                    info.size = len(data)
                    info.mode = 0o644
                    tar.addfile(info, io.BytesIO(data))
    with tarfile.open(archive) as tar:
        entries = tar.getmembers()
        if len(entries) != len(records) or len({p.name for p in entries}) != len(records):
            raise ValueError('Compiled catalog archive inventory differs')
        for member, (name, data) in zip(entries, records):
            if not member.isfile() or member.name != name or tar.extractfile(member).read() != data:
                raise ValueError('Compiled catalog archive bytes differ: ' + name)
    return {'archive': str(archive.relative_to(ROOT)), 'sha256': hashlib.sha256(archive.read_bytes()).hexdigest(),
            'bytes': archive.stat().st_size, 'verified_files': len(records),
            'manifest': str(manifest.relative_to(ROOT)),
            'manifest_sha256': hashlib.sha256(manifest.read_bytes()).hexdigest(),
            'policy': f'{len(documentation_catalog.CATALOGS)} native DocC archives; exact internal filenames, sorted entries and normalized tar/gzip metadata.'}


def preserve_catalog_graphs(graph_root, output):
    """Preserve the exact compiler graph bytes before any semantic guard can fail."""
    inventory = {product: {} for product in documentation_catalog.CATALOGS}
    for product in inventory:
        folder = output / 'symbols' / product
        if folder.exists():
            shutil.rmtree(folder)
        folder.mkdir(parents=True)
    for path in sorted(graph_root.glob('*.symbols.json')):
        if path.is_symlink():
            raise ValueError('Unexpected symbol graph symlink: ' + path.name)
        raw = path.read_bytes()
        data = json.loads(raw)
        product = data['module']['name']
        if product not in inventory:
            continue
        saved = output / 'symbols' / product / path.name
        saved.write_bytes(raw)
        if saved.read_bytes() != raw:
            raise ValueError('Preserved symbol graph bytes differ: ' + path.name)
        inventory[product][path.name] = {
            'sha256': hashlib.sha256(raw).hexdigest(), 'bytes': len(raw),
            'symbols': len(data['symbols']), 'relationships': len(data['relationships'])}
    return inventory


def verified_catalog_graphs(output, product, records):
    """DocC consumes the preserved graph population, not a later scratch extraction."""
    graphs = output / 'symbols' / product
    selected = sorted(records)
    if {path.name for path in graphs.iterdir()} != set(selected):
        raise ValueError('Preserved symbol graph inventory differs: ' + product)
    for name in selected:
        path = graphs / name
        if path.is_symlink() or not path.is_file():
            raise ValueError('Invalid preserved symbol graph: ' + name)
        raw = path.read_bytes()
        if len(raw) != records[name]['bytes'] or hashlib.sha256(raw).hexdigest() != records[name]['sha256']:
            raise ValueError('Preserved symbol graph bytes differ: ' + name)
    count = sum(record['symbols'] for record in records.values())
    if not count:
        raise ValueError('Zero public symbols: ' + product)
    return graphs, selected, count


def main():
    output = ROOT / '.build/handoff/docc'
    output.mkdir(parents=True, exist_ok=True)
    receipt = {'schema_version': 2, 'environment': collect(), 'status': 'failed', 'products': []}
    try:
        if receipt['environment']['status'] != 'passed':
            raise ValueError('Supported native toolchain unavailable')
        command = ['python3', '-B', 'Scripts/test_documentation_site.py']
        receipt['site_regressions'] = run(command, output / 'site-regressions.log', 60)
        if receipt['site_regressions']['exit_code']:
            raise ValueError('Static documentation regression tests failed')
        command = ['python3', '-B', 'Scripts/test_developer_guide.py']
        receipt['developer_guide_regressions'] = run(command, output / 'developer-guide-regressions.log', 60)
        if receipt['developer_guide_regressions']['exit_code']:
            raise ValueError('Developer guide source/route regressions failed')
        command = ['python3', '-B', 'Scripts/test_dxb.py']
        receipt['dxb_regressions'] = run(command, output / 'dxb-regressions.log', 60)
        if receipt['dxb_regressions']['exit_code']:
            raise ValueError('DX-B regression controls failed')
        command = ['python3', '-B', 'Scripts/test_dxc.py']
        receipt['dxc_regressions'] = run(command, output / 'dxc-regressions.log', 60)
        if receipt['dxc_regressions']['exit_code']:
            raise ValueError('DX-C01/C02 regression controls failed')
        command = ['python3', '-B', 'Scripts/test_dxc0305.py']
        receipt['dxc0305_regressions'] = run(command, output / 'dxc0305-regressions.log', 60)
        if receipt['dxc0305_regressions']['exit_code']:
            raise ValueError('DX-C03/C05 regression controls failed')
        command = ['python3', '-B', 'Scripts/test_public_api.py']
        receipt['public_api_regressions'] = run(command, output / 'public-api-regressions.log', 60)
        if receipt['public_api_regressions']['exit_code']:
            raise ValueError('Public API baseline regression tests failed')
        command = ['swift', 'package', 'dump-symbol-graph', '--minimum-access-level', 'public']
        receipt['symbol_graph'] = run(command, output / 'symbol-graph.log', 900)
        if receipt['symbol_graph']['exit_code']:
            raise ValueError('Native symbol graph extraction failed')
        graph_root = ROOT / '.build/out/symbolgraph'
        receipt['raw_catalog_graphs'] = preserve_catalog_graphs(graph_root, output)
        # 2.x public API baseline (ADR 0009): every public change updates the committed listing.
        receipt['public_api'] = public_api.check(graph_root, output / 'PublicAPI.txt')
        if receipt['public_api']['status'] != 'passed':
            raise ValueError('Public API differs from Documentation/Architecture/PublicAPI.txt; '
                             'commit the PublicAPI.txt from this lane\'s artifact if the change is intended')
        symbols = documentation_catalog.public_symbols(graph_root)
        coverage = documentation_catalog.verify_comments(symbols)
        (output / 'coverage.json').write_text(json.dumps(coverage, indent=2) + '\n')
        receipt['coverage'] = coverage
        if coverage['errors']:
            raise ValueError('Incomplete authored public API documentation')
        receipt['schema_examples_documentation'] = schema_example_documentation.check()
        example_source, example_count = documentation_catalog.readme_examples()
        example = ROOT / 'Examples/Consumer/Sources/Consumer/READMEExamples.swift'
        if example.read_text() != example_source:
            raise ValueError('README Swift examples differ from the compiled consumer')
        command = ['swift', 'run', '--package-path', 'Examples/Consumer', 'Consumer']
        receipt['readme_examples'] = dict(run(command, output / 'readme-examples.log', 900), executable_fences=example_count)
        if receipt['readme_examples']['exit_code']:
            raise ValueError('Compiled README examples failed')
        command = ['python3', '-B', 'Scripts/qualify_schema_examples.py', '--output', str(output.relative_to(ROOT) / 'schema-examples-consumer'), '--scratch-path', '.build']
        receipt['schema_examples_consumer'] = run(command, output / 'schema-examples-consumer.log', 900)
        if receipt['schema_examples_consumer']['exit_code']:
            raise ValueError('Public schema-examples consumer or compiler boundaries failed')
        guide_output = output / 'developer-guide'
        command = ['python3', '-B', 'Scripts/qualify_developer_guide.py', '--output', str(guide_output.relative_to(ROOT))]
        receipt['developer_guide_execution'] = run(command, output / 'developer-guide.log', 900)
        receipt['developer_guide'] = json.loads((guide_output / 'receipt.json').read_text())
        if receipt['developer_guide_execution']['exit_code'] or receipt['developer_guide']['status'] != 'PASS_DEVELOPER_GUIDE':
            raise ValueError('Executable Developer Guide qualification failed')
        dxb_output = output / 'dxb-consumers'
        command = ['python3', '-B', 'Scripts/qualify_dxb.py', '--output', str(dxb_output.relative_to(ROOT))]
        receipt['dxb_execution'] = run(command, output / 'dxb-consumers.log', 1500)
        receipt['dxb_consumers'] = json.loads((dxb_output / 'receipt.json').read_text())
        if receipt['dxb_execution']['exit_code'] or receipt['dxb_consumers']['status'] != 'PASS_DXB_CONSUMERS':
            raise ValueError('Independent DX-B consumers failed')
        dxc_output = output / 'dxc-consumers'
        command = ['python3', '-B', 'Scripts/qualify_dxc.py', '--output', str(dxc_output.relative_to(ROOT))]
        receipt['dxc_execution'] = run(command, output / 'dxc-consumers.log', 1500)
        receipt['dxc_consumers'] = json.loads((dxc_output / 'receipt.json').read_text())
        if receipt['dxc_execution']['exit_code'] or receipt['dxc_consumers']['status'] != 'PASS_DXC_CONSUMERS':
            raise ValueError('Independent DX-C01/C02 consumers failed')
        wave_output = output / 'dxc0305-consumers'
        command = ['python3', '-B', 'Scripts/qualify_dxc0305.py', '--output', str(wave_output.relative_to(ROOT))]
        receipt['dxc0305_execution'] = run(command, output / 'dxc0305-consumers.log', 1500)
        receipt['dxc0305_consumers'] = json.loads((wave_output / 'receipt.json').read_text())
        if receipt['dxc0305_execution']['exit_code'] or receipt['dxc0305_consumers']['status'] != 'PASS_DXC0305_CONSUMERS':
            raise ValueError('Independent DX-C03/C04 consumers failed')
        links = documentation_pages.source_links(source_commit(), ROOT)
        for product in documentation_catalog.CATALOGS:
            graphs, selected, count = verified_catalog_graphs(
                output, product, receipt['raw_catalog_graphs'][product])
            diagnostic = output / (product + '-diagnostics.json')
            diagnostic.unlink(missing_ok=True)
            command = ['xcrun', 'docc', 'convert', str(ROOT / 'Sources' / product / 'Documentation.docc'),
                       '--additional-symbol-graph-dir', str(graphs), '--output-dir', str(output / (product + '.doccarchive')),
                       '--fallback-bundle-identifier', 'org.swift-json.' + product,
                       '--warnings-as-errors', '--diagnostics-file', str(diagnostic), *links]
            entry = dict(run(command, output / (product + '.log'), 180), product=product,
                         public_symbols=count, graphs=selected,
                         diagnostics=json.loads(diagnostic.read_text()) if diagnostic.exists() else None)
            receipt['products'].append(entry)
            if entry['exit_code']:
                raise ValueError('DocC failed: ' + product)
            entry['curated_articles'] = documentation_catalog.verify_curated_articles(
                output / (product + '.doccarchive'), ROOT / 'Sources' / product / 'Documentation.docc', product)
        receipt['catalog_bundle'] = package_catalogs(output)
        command = ['python3', '-B', 'Scripts/build_documentation_site.py']
        receipt['site_build'] = run(command, output / 'pages-site.log', 1800)
        receipt['site'] = json.loads((ROOT / '.build/handoff/pages/receipt.json').read_text())
        if receipt['site_build']['exit_code'] or receipt['site']['status'] != 'passed':
            raise ValueError('Static documentation site failed')
        receipt['status'] = 'passed'
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        receipt['error'] = str(error)
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
