#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""DX-A semantic graph gate: permit doc text/position changes, not API changes."""
import hashlib
import json
import pathlib
import urllib.parse

from documentation_catalog import CATALOGS

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASELINE = ROOT / 'Documentation/Architecture/Release1.12/DXASemanticGraph.json'


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()


def source_path(uri, root):
    path = pathlib.Path(urllib.parse.unquote(urllib.parse.urlparse(uri).path))
    if path.is_absolute():
        path = path.resolve().relative_to(root.resolve())
    if not path.parts or path.parts[0] != 'Sources' or '..' in path.parts:
        raise ValueError('Public declaration source is outside the expected tree: '+uri)
    return path.as_posix()


def project(graph, root=ROOT):
    # Keep every compiler field except documentation and declaration positions.
    # Ignore toolchain generator spelling only; preserve format and target metadata.
    g = json.loads(json.dumps(graph))
    g['metadata'].pop('generator', None)
    for symbol in g['symbols']:
        symbol.pop('docComment',None)
        loc = symbol.get('location')
        if loc is not None:
            loc['uri'] = source_path(loc['uri'],root)
            loc.pop('position',None)
    g['symbols'].sort(key=lambda s:s['identifier']['precise'])
    g['relationships'].sort(key=canonical)
    return g


def inventory(graphs, root=ROOT):
    result = {}
    precise = set()
    for name,g in sorted(graphs.items()):
        if g['module']['name'] not in CATALOGS:
            raise ValueError('Unexpected public graph module: '+name)
        normalized=project(g,root)
        ids=[s['identifier']['precise'] for s in g['symbols']]
        if len(set(ids))!=len(ids) or set(ids)&precise:
            raise ValueError('Duplicate graph symbol: '+name)
        precise.update(ids)
        result[name]={'sha256':hashlib.sha256(canonical(normalized)).hexdigest(),
                      'symbols':len(ids),'relationships':len(g['relationships']),
                      'authored':sum('location' in s and s['kind']['identifier']!='swift.extension' for s in g['symbols'])}
    return result


def check(graph_root, root=ROOT, baseline=BASELINE):
    expected=json.loads(baseline.read_text())
    if expected['schema_version']!=1 or expected['scope']!='DX-A documentation-only':
        raise ValueError('Unexpected semantic baseline policy')
    graphs={p.name:json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs={n:g for n,g in graphs.items() if g['module']['name'] in CATALOGS}
    actual=inventory(graphs,root)
    if actual!=expected['graphs']:
        missing=sorted(set(expected['graphs'])-set(actual)); extra=sorted(set(actual)-set(expected['graphs']))
        changed=sorted(k for k in set(actual)&set(expected['graphs']) if actual[k]!=expected['graphs'][k])
        raise ValueError(f'DX-A semantic API differs: missing={missing}, extra={extra}, changed={changed}')
    return {'status':'PASS_SEMANTIC_GRAPH','graphs':len(actual),'symbols':sum(v['symbols'] for v in actual.values()),
            'relationships':sum(v['relationships'] for v in actual.values()),'authored':sum(v['authored'] for v in actual.values()),
            'baseline_sha256':hashlib.sha256(baseline.read_bytes()).hexdigest()}
