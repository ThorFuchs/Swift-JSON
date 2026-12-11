#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exact C01/C02 additions, then the unchanged DX-B and DX-A graph checks."""
import collections
import copy
import hashlib
import json
from developer_guide_graph import ROOT, BASELINE, inventory, source_path, CATALOGS, canonical
import dxb_graph

SPEC = ROOT / 'Documentation/Architecture/Release1.12/DXC01C02Additions.json'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def strip_c(graphs, spec, root=ROOT):
    require(spec['schema_version'] == 1 and spec['scope'] == 'DX-C01/C02 additive candidate, not release-admitted', 'Wrong C policy')
    rows = spec['additions']
    links = spec['relationships']
    require(len(rows) == 40 and len(links) == 41, 'Wrong C population')
    keys = [(a['graph'], tuple(a['path'])) for a in rows]
    ids = {a['precise'] for a in rows}
    require(len(set(keys)) == len(ids) == len(rows), 'Duplicate C policy row')
    full = inventory(graphs, root)
    reduced = copy.deepcopy(graphs)
    observed = []
    for a in rows:
        g = reduced.get(a['graph'])
        require(g is not None, 'Missing owner graph: '+a['graph'])
        candidates = [s for s in g['symbols'] if s['pathComponents'] == a['path']]
        label = '.'.join(a['path'])
        require(len(candidates) == 1, 'Missing or duplicate C declaration: '+label)
        s = candidates[0]
        require(s['identifier']['precise'] == a['precise'] and s['kind']['identifier'] == a['kind'] and s['accessLevel'] == 'public', 'C declaration identity changed: '+label)
        require(s['names']['title'] == a['path'][-1], 'C name changed: '+label)
        require(source_path(s['location']['uri'],root) == a['source'], 'C owner source changed: '+label)
        require(dxb_graph.declaration(s) == a['declaration'], 'C signature/default changed: '+label)
        require([f['preciseIdentifier'] for f in s['declarationFragments'] if f['kind']=='typeIdentifier'] == a['type_ids'], 'C type identity changed: '+label)
        require(s.get('functionSignature') == a['function_signature'] and s.get('swiftExtension') == a['swift_extension'], 'C signature metadata changed: '+label)
        require(set(s) <= {'accessLevel','declarationFragments','docComment','functionSignature','identifier','kind','location','names','pathComponents','swiftExtension'}, 'Unexpected C declaration metadata: '+label)
        require('docComment' in s, 'Missing C documentation: '+label)
        g['symbols'].remove(s)
        observed.append(a['precise'])
    actual = [{'graph':name,'relationship':r} for name,g in reduced.items() for r in g['relationships'] if r['source'] in ids or r['target'] in ids]
    require(collections.Counter(map(canonical,actual)) == collections.Counter(map(canonical,links)), 'C relationship population changed')
    for item in links:
        reduced[item['graph']]['relationships'].remove(item['relationship'])
    prior = inventory(reduced,root)
    require(sum(v['symbols'] for v in full.values()) == sum(v['symbols'] for v in prior.values())+40 and sum(v['relationships'] for v in full.values()) == sum(v['relationships'] for v in prior.values())+41 and sum(v['authored'] for v in full.values()) == sum(v['authored'] for v in prior.values())+40, 'Unexpected C cardinality')
    return reduced, {'symbols':sum(v['symbols'] for v in full.values()),'relationships':sum(v['relationships'] for v in full.values()),'authored':sum(v['authored'] for v in full.values()),'graphs':len(full),'additions':observed}


def check(graph_root, root=ROOT, spec_path=SPEC):
    graphs={p.name:json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs={n:g for n,g in graphs.items() if g['module']['name'] in CATALOGS}
    reduced,result=strip_c(graphs,json.loads(spec_path.read_text()),root)
    prior=dxb_graph.verify(reduced,json.loads(dxb_graph.SPEC.read_text()),json.loads(BASELINE.read_text()),root)
    require(prior['status']=='PASS_EXACT_ADDITIVE_GRAPH','Retained DX-B graph not qualified')
    result.update(status='PASS_DXC01C02_ADDITIVE_GRAPH',retained_dxb=prior,spec_sha256=hashlib.sha256(spec_path.read_bytes()).hexdigest())
    return result
