#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Require exactly the JSONHTMLPreviewModel declarations, then H01 and every earlier additive guard."""
import copy
import hashlib
import json
from developer_guide_graph import ROOT, CATALOGS, inventory
import dxc0305_graph
import h01_graph

SPEC = ROOT / 'Documentation/Architecture/PreviewModelAdditions.json'
OWNERS = ('JSONHTMLInlineNode', 'JSONHTMLMathExpression', 'JSONHTMLPreviewColor', 'JSONHTMLPreviewDiagnostic',
          'JSONHTMLPreviewImage', 'JSONHTMLPreviewModel', 'JSONHTMLValuePreview')
require = dxc0305_graph.require


def strip_preview_model(graphs, spec, root=ROOT):
    require(spec['schema_version'] == 1 and spec['scope'] == 'JSONHTMLPreviewModel additive candidate, not release-admitted', 'Wrong preview model policy')
    require(tuple(spec['owners']) == OWNERS and spec['graph'] == 'JSONHTML.symbols.json', 'Wrong preview model owners')
    before = inventory(graphs, root)
    reduced = copy.deepcopy(graphs)
    g = reduced.get(spec['graph'])
    require(g is not None, 'Missing JSONHTML graph')
    # Every symbol owned by the new types, and only those, is the admitted population.
    owned = [s for s in g['symbols'] if s['pathComponents'][0] in OWNERS]
    actual = sorted(({'precise': s['identifier']['precise'], 'pathComponents': s['pathComponents'],
                      'kind': s['kind']['identifier']} for s in owned), key=lambda x: x['precise'])
    require(actual == spec['symbols'], 'Preview model declaration population differs')
    for s in owned:
        synthesized = '::SYNTHESIZED::' in s['identifier']['precise']
        require(s['accessLevel'] == 'public' and (synthesized or 'docComment' in s), 'Undocumented or non-public preview model symbol: ' + str(s['pathComponents']))
    ids = {s['precise'] for s in spec['symbols']}
    for s in owned:
        g['symbols'].remove(s)
    for name, other in reduced.items():
        if name != spec['graph']:
            require(not any(r['source'] in ids or r['target'] in ids for r in other['relationships']), 'Preview model symbol escapes its graph: ' + name)
    key = lambda r: (r['kind'], r['source'], r['target'])
    touching = [r for r in g['relationships'] if r['source'] in ids or r['target'] in ids]
    require(sorted(map(key, touching)) == sorted(map(key, spec['relationships'])), 'Preview model relationship population differs')
    for r in touching:
        g['relationships'].remove(r)
    after = inventory(reduced, root)
    require(sum(x['symbols'] for x in before.values()) == sum(x['symbols'] for x in after.values()) + len(spec['symbols']), 'Wrong preview model symbol delta')
    require(sum(x['relationships'] for x in before.values()) == sum(x['relationships'] for x in after.values()) + len(spec['relationships']), 'Wrong preview model relationship delta')
    return reduced, {'symbols': sum(x['symbols'] for x in before.values()), 'relationships': sum(x['relationships'] for x in before.values()),
                     'graphs': len(before), 'additions': sorted(ids)}


def check(graph_root, root=ROOT):
    graphs = {p.name: json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs = {n: g for n, g in graphs.items() if g['module']['name'] in CATALOGS}
    return check_reduced(graphs, root)


def check_reduced(graphs, root=ROOT):
    reduced, result = strip_preview_model(graphs, json.loads(SPEC.read_text()), root)
    prior = h01_graph.check_reduced(reduced, root)
    result.update(status='PASS_PREVIEW_MODEL_ADDITIVE_GRAPH', retained_h01=prior, spec_sha256=hashlib.sha256(SPEC.read_bytes()).hexdigest())
    return result
