#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Require exactly the JSONC (#140) declarations, then the preview model and every earlier additive guard."""
import copy
import hashlib
import json
from developer_guide_graph import ROOT, CATALOGS, inventory
import dxc0305_graph
import preview_model_graph

SPEC = ROOT / 'Documentation/Architecture/JSONCAdditions.json'
require = dxc0305_graph.require


def strip_jsonc(graphs, spec, root=ROOT):
    require(spec['schema_version'] == 1 and spec['scope'] == 'JSONC (#140) additive candidate for 2.0', 'Wrong JSONC graph policy')
    before = inventory(graphs, root)
    reduced = copy.deepcopy(graphs)
    ids = {s['precise'] for s in spec['symbols']}
    require(len(ids) == len(spec['symbols']), 'Duplicate JSONC symbol in spec')
    for wanted in spec['symbols']:
        g = reduced.get(wanted['graph'])
        require(g is not None, 'Missing JSONC owner graph: ' + wanted['graph'])
        matching = [s for s in g['symbols'] if s['identifier']['precise'] == wanted['precise']]
        require(len(matching) == 1, 'Missing JSONC symbol: ' + str(wanted['pathComponents']))
        s = matching[0]
        require(s['pathComponents'] == wanted['pathComponents'] and s['kind']['identifier'] == wanted['kind'], 'Wrong JSONC symbol shape: ' + str(wanted['pathComponents']))
        synthesized = '::SYNTHESIZED::' in s['identifier']['precise']
        require(s['accessLevel'] == 'public' and (synthesized or 'docComment' in s), 'Undocumented or non-public JSONC symbol: ' + str(s['pathComponents']))
        g['symbols'].remove(s)
    key = lambda r: (r['kind'], r['source'], r['target'])
    for name, g in reduced.items():
        touching = [r for r in g['relationships'] if r['source'] in ids or r['target'] in ids]
        expected = [(r['kind'], r['source'], r['target']) for r in spec['relationships'] if r['graph'] == name]
        require(sorted(map(key, touching)) == sorted(expected), 'JSONC relationship population differs in ' + name)
        for r in touching:
            g['relationships'].remove(r)
    # Members added to existing types: relationships whose source is new but target retained.
    after = inventory(reduced, root)
    total = lambda inv, k: sum(x[k] for x in inv.values())
    require(total(before, 'symbols') == total(after, 'symbols') + len(spec['symbols']), 'Wrong JSONC symbol delta')
    require(total(before, 'relationships') == total(after, 'relationships') + len(spec['relationships']), 'Wrong JSONC relationship delta')
    return reduced, {'symbols': total(before, 'symbols'), 'relationships': total(before, 'relationships'),
                     'graphs': len(before), 'additions': sorted(ids)}


def check(graph_root, root=ROOT):
    graphs = {p.name: json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs = {n: g for n, g in graphs.items() if g['module']['name'] in CATALOGS}
    reduced, result = strip_jsonc(graphs, json.loads(SPEC.read_text()), root)
    prior = preview_model_graph.check_reduced(reduced, root)
    result.update(status='PASS_JSONC_ADDITIVE_GRAPH', retained_preview_model=prior, spec_sha256=hashlib.sha256(SPEC.read_bytes()).hexdigest())
    return result
