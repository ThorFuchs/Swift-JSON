#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Require the exact five C03/C04 declarations, then every earlier additive guard."""
import collections
import copy
import hashlib
import json
from developer_guide_graph import ROOT, BASELINE, CATALOGS, inventory, project, canonical
import dxc_graph
import dxb_graph

SPEC = ROOT / 'Documentation/Architecture/Release1.12/DXC03C05Additions.json'
EXPECTED = {
    ('JSONTransformProgram', 'collectComplete(input:bindings:limits:source:)'),
    ('NDJSONValueSequence', 'collectComplete(maximumCount:)'),
    ('JSONTopLevelArraySequence', 'collectComplete(maximumCount:)'),
    ('JSONHTMLRenderingOptions', 'staticSyntax(title:theme:limits:)'),
    ('JSONHTMLRenderingOptions', 'interactiveInspection(title:theme:limits:)'),
}
require = dxc_graph.require


def strip_wave(graphs, spec, root=ROOT):
    require(spec['schema_version'] == 1 and spec['scope'] == 'DX-C03/C05 additive candidate, not release-admitted', 'Wrong wave policy')
    rows = spec['additions']
    require(len(rows) == 5 and {tuple(x['symbol']['pathComponents']) for x in rows} == EXPECTED, 'Wrong declaration population')
    ids = {x['symbol']['identifier']['precise'] for x in rows}
    require(len(ids) == 5, 'Duplicate addition identity')
    before = inventory(graphs, root)
    reduced = copy.deepcopy(graphs)
    for row in rows:
        name, want = row['graph'], row['symbol']
        g = reduced.get(name)
        require(g is not None, 'Missing owner graph: '+name)
        matches = [s for s in g['symbols'] if s['pathComponents'] == want['pathComponents']]
        require(len(matches) == 1, 'Missing or duplicate declaration: '+str(want['pathComponents']))
        actual = matches[0]
        normalized = project(dict(g, symbols=[actual], relationships=[]), root)['symbols'][0]
        require(normalized == want and actual['accessLevel'] == 'public' and 'docComment' in actual, 'Declaration differs: '+str(want['pathComponents']))
        g['symbols'].remove(actual)
    observed = [{'graph':name,'relationship':r} for name,g in reduced.items() for r in g['relationships'] if r['source'] in ids or r['target'] in ids]
    links = spec['relationships']
    require(len(links) == 5 and collections.Counter(map(canonical, observed)) == collections.Counter(map(canonical, links)), 'Wrong relationship population')
    for row in links:
        reduced[row['graph']]['relationships'].remove(row['relationship'])
    after = inventory(reduced, root)
    for key in ('authored','symbols','relationships'):
        require(sum(x[key] for x in before.values()) == sum(x[key] for x in after.values()) + 5, 'Wrong '+key+' delta')
    return reduced, {'symbols':sum(x['symbols'] for x in before.values()), 'relationships':sum(x['relationships'] for x in before.values()), 'authored':sum(x['authored'] for x in before.values()), 'graphs':len(before), 'additions':sorted(ids)}


def check(graph_root, root=ROOT):
    graphs = {p.name:json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs = {n:g for n,g in graphs.items() if g['module']['name'] in CATALOGS}
    return check_reduced(graphs, root)


def check_reduced(graphs, root=ROOT):
    """Run this wave and every earlier guard on graphs a later wave already reduced."""
    reduced, result = strip_wave(graphs, json.loads(SPEC.read_text()), root)
    prior, c = dxc_graph.strip_c(reduced, json.loads(dxc_graph.SPEC.read_text()), root)
    b = dxb_graph.verify(prior, json.loads(dxb_graph.SPEC.read_text()), json.loads(BASELINE.read_text()), root)
    c.update(status='PASS_DXC01C02_ADDITIVE_GRAPH',retained_dxb=b,spec_sha256=hashlib.sha256(dxc_graph.SPEC.read_bytes()).hexdigest())
    result.update(status='PASS_DXC03C05_ADDITIVE_GRAPH',retained_dxc=c,spec_sha256=hashlib.sha256(SPEC.read_bytes()).hexdigest())
    return result
