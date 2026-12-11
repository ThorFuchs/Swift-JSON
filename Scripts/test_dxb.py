#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Synthetic negative graph/receipt controls, not real compiler or consumer execution."""
import copy
import json
import pathlib
import tempfile
import unittest
import subprocess
import contextlib
import io
from unittest import mock
import dxb_graph as graph
import qualify_dxb as runner
from test_discovery import DISCOVERY, check_dxb


class GraphControls(unittest.TestCase):
    def setUp(self):
        self.spec=json.loads(graph.SPEC.read_text())
        self.graphs={}
        for a in self.spec['additions']:
            g=self.graphs.setdefault(a['graph'],{'module':{'name':a['graph'].split('.')[0]},'metadata':{'generator':'fixture'},'symbols':[],'relationships':[]})
            if not any(s['identifier']['precise']==a['owner_id'] for s in g['symbols']):
                g['symbols'].append({'identifier':{'precise':a['owner_id']},'kind':{'identifier':'swift.struct'},'pathComponents':[a['owner']],'accessLevel':'public','location':{'uri':a['source']}})
        self.baseline={'schema_version':1,'scope':'DX-A documentation-only','graphs':graph.inventory(self.graphs)}
        for a in self.spec['additions']:
            g=self.graphs[a['graph']];sid='fixture:'+a['id']
            types=[{'kind':'typeIdentifier','preciseIdentifier':v,'spelling':''} for v in a['type_ids']]
            s={'identifier':{'precise':sid},'kind':{'identifier':'swift.method'},'accessLevel':'public','location':{'uri':a['source']},'pathComponents':[a['owner'],a['method']], 'names':{'title':a['method']},'docComment':{'lines':[{'text':'fixture'}]},'declarationFragments':[{'kind':'text','spelling':a['declaration']},*types], 'functionSignature':{'parameters':[],'returns':types}}
            if a['swift_extension'] is not None:s['swiftExtension']=a['swift_extension']
            g['symbols'].append(s);g['relationships'].append({'kind':'memberOf','source':sid,'target':a['owner_id']})
    def run_graph(self): return graph.verify(self.graphs,self.spec,self.baseline)
    def first(self):
        return next(s for s in self.graphs['JSON.symbols.json']['symbols'] if s['identifier']['precise']=='fixture:B01.1')
    def test_exact_additions(self): self.assertEqual(len(self.run_graph()['additions']),11)
    def test_missing(self):
        self.graphs['JSON.symbols.json']['symbols'].remove(self.first())
        with self.assertRaises(ValueError): self.run_graph()
    def test_extra(self):
        s=copy.deepcopy(self.first());s['pathComponents'][-1]='unexpected()';s['identifier']['precise']='fixture:unexpected';self.graphs['JSON.symbols.json']['symbols'].append(s)
        with self.assertRaises(ValueError): self.run_graph()
    def test_changed_signature(self):
        self.first()['declarationFragments'][0]['spelling']+='?'
        with self.assertRaises(ValueError): self.run_graph()
    def test_type_id(self):
        self.first()['declarationFragments'][1]['preciseIdentifier']='wrong'
        with self.assertRaises(ValueError): self.run_graph()
    def test_relocated(self):
        self.first()['location']['uri']='Sources/JSON/Wrong.swift'
        with self.assertRaises(ValueError): self.run_graph()
    def test_availability(self):
        self.first()['availability']=[{'domain':'macOS','introduced':{'major':27}}]
        with self.assertRaises(ValueError): self.run_graph()
    def test_new_relation(self):
        self.graphs['JSON.symbols.json']['relationships'].append({'kind':'conformsTo','source':'fixture:B01.1','target':'wrong'})
        with self.assertRaises(ValueError): self.run_graph()
    def test_old_symbol_change(self):
        self.graphs['JSON.symbols.json']['symbols'][0]['kind']['identifier']='swift.class'
        with self.assertRaises(ValueError): self.run_graph()
    def test_duplicate_identity(self):
        self.graphs['JSON.symbols.json']['symbols'].append(copy.deepcopy(self.first()))
        with self.assertRaises(ValueError): self.run_graph()


class DiscoveryControls(unittest.TestCase):
    def test_exact(self): self.assertTrue(check_dxb({'function_names':DISCOVERY['dxb_function_ids']}))
    def test_missing_duplicate(self):
        ids=DISCOVERY['dxb_function_ids']
        for bad in (ids[:-1],ids+ids[:1],ids[:-1]+['JSONTests.dxbUnexpected()']):
            self.assertFalse(check_dxb({'function_names':bad}))
    def test_shared(self): self.assertTrue(check_dxb({'function_names':[x for x in DISCOVERY['dxb_function_ids'] if '.dxbShared' in x]},shared=True))


class ConsumerControls(unittest.TestCase):
    def trial(self,mode):
        with tempfile.TemporaryDirectory() as d:
            out=pathlib.Path(d)/'receipt'
            def fake(args,**kw):
                marker=runner.TARGETS.get(args[-1])
                return subprocess.CompletedProcess(args,1 if mode=='failure' else 0,(('wrong' if mode=='marker' else marker)+'\n').encode() if marker else b'',b'')
            with mock.patch.object(runner,'collect',return_value={'status':'blocked' if mode=='unsupported' else 'passed'}), mock.patch.object(runner,'snapshot',return_value={'fixed':'bytes'}), mock.patch.object(runner.subprocess,'run',side_effect=fake),contextlib.redirect_stdout(io.StringIO()):
                code=runner.execute(out)
            return code,json.loads((out/'receipt.json').read_text())
    def test_exact_markers(self):
        code,r=self.trial('ok');self.assertEqual(code,0);self.assertEqual(len(r['commands']),10);self.assertEqual(len(r['markers']),8)
    def test_failure(self): self.assertEqual(self.trial('failure')[0],1)
    def test_marker_failure(self): self.assertEqual(self.trial('marker')[0],1)
    def test_unsupported(self):
        code,r=self.trial('unsupported');self.assertEqual(code,1);self.assertEqual(r['commands'],[])


if __name__=='__main__': unittest.main(verbosity=2)
