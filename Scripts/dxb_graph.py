#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Require exactly the eleven reviewed additions and every unchanged DX-A graph record."""
import copy
import hashlib
import json
from developer_guide_graph import ROOT, BASELINE, inventory, source_path, CATALOGS

SPEC = ROOT / 'Documentation/Architecture/Release1.12/DXBAdditions.json'
EXPECTED_IDS = ('B01.1','B01.2','B01.3','B02.1','B03.1','B03.2','B03.3','B03.4','B04.1','B04.2','B05.1')


def require(ok, message):
    if not ok:
        raise ValueError(message)


def declaration(symbol):
    return ''.join(f['spelling'] for f in symbol['declarationFragments'])


def verify(graphs, spec, baseline, root=ROOT):
    require(spec['schema_version'] == 1 and spec['scope'] == 'DX-B additive candidate, not release-admitted', 'Wrong additive policy')
    require(baseline['schema_version'] == 1 and baseline['scope'] == 'DX-A documentation-only', 'Wrong retained baseline')
    additions = spec['additions']
    require(tuple(a['id'] for a in additions) == EXPECTED_IDS, 'Wrong addition population')
    # Reject duplicate precise identities across both retained and added symbols first.
    full = inventory(graphs, root)
    reduced = copy.deepcopy(graphs)
    observed = []
    for a in additions:
        g = reduced.get(a['graph'])
        require(g is not None, 'Missing owner graph: '+a['id'])
        matching = [s for s in g['symbols'] if s['pathComponents'] == [a['owner'],a['method']]]
        require(len(matching) == 1, 'Missing or duplicate added method: '+a['id'])
        s = matching[0]
        sid = s['identifier']['precise']
        require(s['kind']['identifier'] == 'swift.method' and s['accessLevel'] == 'public' and '::SYNTHESIZED::' not in sid, 'Wrong visibility or kind: '+a['id'])
        require(s['names']['title'] == a['method'], 'Wrong method title: '+a['id'])
        require(source_path(s['location']['uri'], root) == a['source'], 'Wrong declaration source: '+a['id'])
        require(declaration(s) == a['declaration'], 'Wrong signature/default: '+a['id'])
        require([f['preciseIdentifier'] for f in s['declarationFragments'] if f['kind']=='typeIdentifier'] == a['type_ids'], 'Wrong signature type identity: '+a['id'])
        require(s.get('swiftExtension') == a['swift_extension'], 'Wrong extension owner: '+a['id'])
        require(set(s) <= {'accessLevel','declarationFragments','docComment','functionSignature','identifier','kind','location','names','pathComponents','swiftExtension'}, 'Unexpected method metadata: '+a['id'])
        require('docComment' in s and 'functionSignature' in s, 'Missing method metadata: '+a['id'])
        # Cross-check actual functionSignature type IDs against the same declaration.
        fragments = [f for p in s['functionSignature']['parameters'] for f in p['declarationFragments']] + s['functionSignature']['returns']
        require([f['preciseIdentifier'] for f in fragments if f['kind']=='typeIdentifier'] == a['type_ids'], 'Function signature type identity differs: '+a['id'])
        require(any(x['identifier']['precise']==a['owner_id'] and x['pathComponents']==[a['owner']] for x in g['symbols']), 'Missing exact method owner: '+a['id'])
        links = [(name,r) for name,graph in reduced.items() for r in graph['relationships'] if r['source']==sid or r['target']==sid]
        wanted = {'kind':'memberOf','source':sid,'target':a['owner_id']}
        require(links == [(a['graph'],wanted)], 'Unexpected new relationship: '+a['id'])
        g['symbols'].remove(s)
        g['relationships'].remove(wanted)
        observed.append({'id':a['id'],'precise':sid,'declaration':a['declaration'],'source':a['source']})
    retained = inventory(reduced,root)
    expected = baseline['graphs']
    require(retained == expected, 'Retained DX-A semantic graph differs: missing='+str(sorted(set(expected)-set(retained)))+' extra='+str(sorted(set(retained)-set(expected)))+' changed='+str(sorted(k for k in set(expected)&set(retained) if expected[k]!=retained[k])))
    sums = lambda x,k: sum(v[k] for v in x.values())
    require(sums(full,'symbols') == sums(expected,'symbols') + 11 and sums(full,'relationships') == sums(expected,'relationships') + 11 and sums(full,'authored') == sums(expected,'authored') + 11, 'Wrong additive cardinality')
    return {'status':'PASS_EXACT_ADDITIVE_GRAPH','graphs':len(full),'retained_symbols':sums(expected,'symbols'),'retained_relationships':sums(expected,'relationships'), 'symbols':sums(full,'symbols'),'relationships':sums(full,'relationships'),'authored':sums(full,'authored'),'additions':observed}


def check(graph_root, root=ROOT, spec_path=SPEC, baseline_path=BASELINE):
    graphs={p.name:json.loads(p.read_bytes()) for p in sorted(graph_root.glob('*.symbols.json'))}
    graphs={n:g for n,g in graphs.items() if g['module']['name'] in CATALOGS}
    result=verify(graphs,json.loads(spec_path.read_text()),json.loads(baseline_path.read_text()),root)
    result['spec_sha256']=hashlib.sha256(spec_path.read_bytes()).hexdigest()
    result['retained_baseline_sha256']=hashlib.sha256(baseline_path.read_bytes()).hexdigest()
    return result
