#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Synthetic additive graph, discovery, guide and consumer receipt negative controls."""
import contextlib
import copy
import io
import json
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock
import dxc0305_graph as graph
import qualify_dxc0305 as runner
import qualify_jsonpath_cli as cli
from test_discovery import DISCOVERY, check_dxc0305, check_wasi_dx_functions, check_patch121, check_wasi_patch121_functions
from wasm_support import module_identity, verify_modules


class GraphControls(unittest.TestCase):
    def setUp(self):
        self.spec=json.loads(graph.SPEC.read_text());self.graphs={}
        for a in self.spec['additions']:
            g=self.graphs.setdefault(a['graph'],{'module':{'name':a['graph'].split('.')[0]},'metadata':{'generator':'fixture'},'symbols':[],'relationships':[]})
            s=copy.deepcopy(a['symbol']);s['docComment']={'lines':[{'text':'fixture'}]};g['symbols'].append(s)
        for a in self.spec['relationships']:self.graphs[a['graph']]['relationships'].append(a['relationship'])
        self.name=next(iter(self.graphs));self.g=self.graphs[self.name];self.first=self.g['symbols'][0]
        self.old={'identifier':{'precise':'fixture:old'},'kind':{'identifier':'swift.struct'},'accessLevel':'public','location':{'uri':'Sources/JSON/Old.swift'},'pathComponents':['Old']}
        self.g['symbols'].append(self.old)
    def run_graph(self):return graph.strip_wave(self.graphs,self.spec)
    def test_exact(self):
        reduced,result=self.run_graph();self.assertEqual(len(result['additions']),5);self.assertEqual(reduced[self.name]['symbols'],[self.old])
    def test_missing(self):
        self.g['symbols'].remove(self.first)
        with self.assertRaises(ValueError):self.run_graph()
    def test_duplicate(self):
        self.g['symbols'].append(copy.deepcopy(self.first))
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_signature(self):
        self.first['declarationFragments'][0]['spelling']+='?'
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_source(self):
        self.first['location']['uri']='Sources/JSON/Wrong.swift'
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_availability(self):
        self.first['availability']=[{'domain':'macOS','introduced':{'major':99}}]
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_generic(self):
        self.first['swiftGenerics']={'parameters':[],'constraints':[]}
        with self.assertRaises(ValueError):self.run_graph()
    def test_missing_doc(self):
        self.first.pop('docComment')
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_relationship(self):
        self.g['relationships'].append({'kind':'memberOf','source':self.first['identifier']['precise'],'target':'wrong'})
        with self.assertRaises(ValueError):self.run_graph()
    def test_missing_relationship(self):
        self.g['relationships'].pop()
        with self.assertRaises(ValueError):self.run_graph()
    def test_unknown_not_stripped(self):
        extra=copy.deepcopy(self.old);extra['identifier']['precise']='other';extra['pathComponents']=['Other'];self.g['symbols'].append(extra)
        reduced,_=self.run_graph();self.assertIn(extra,reduced[self.name]['symbols'])


class GuideControls(unittest.TestCase):
    def test_source_bindings(self):
        guide=(graph.ROOT/'Documentation/DeveloperGuide/CompleteOperations.md').read_text()
        for name,module,article in [('DXCCompleteTransform','JSONTransform','CompleteCollection'),('DXCCompleteStreaming','JSONStreaming','CompleteCollection'),('DXCRenderingPresets','JSONHTML','RenderingPresets')]:
            s=(runner.PACKAGE/'Sources'/name/'main.swift').read_text();fence='```swift\n'+s+'```'
            self.assertEqual(guide.count(fence),1);doc=graph.ROOT/'Sources'/module/'Documentation.docc'
            self.assertEqual((doc/(article+'.md')).read_text().count(fence),1)
            self.assertEqual((doc/(module+'.md')).read_text().count('- <doc:'+article+'>'),1)


class DiscoveryControls(unittest.TestCase):
    def test_exact(self):self.assertTrue(check_dxc0305({'function_names':DISCOVERY['dxc0305_function_ids']}))
    def test_missing_duplicate_unexpected(self):
        ids=DISCOVERY['dxc0305_function_ids']
        for bad in (ids[:-1],ids+ids[:1],ids[:-1]+['JSONTests.dxWaveUnexpected()']):self.assertFalse(check_dxc0305({'function_names':bad}))
    def test_shared(self):self.assertTrue(check_dxc0305({'function_names':[x for x in DISCOVERY['dxc0305_function_ids'] if '.dxWaveShared' in x]},shared=True))
    def test_cli(self):self.assertTrue(check_dxc0305({'function_names':[x for x in DISCOVERY['dxc0305_function_ids'] if x.startswith('JSONCLITests.')]},cli_only=True))


class Patch121Controls(unittest.TestCase):
    def test_exact_native_and_cli_population(self):
        ids = DISCOVERY['patch121_function_ids']
        self.assertTrue(check_patch121({'function_names': ids}))
        self.assertTrue(check_patch121({'function_names': [x for x in ids if x.startswith('JSONCLITests.')]}, cli_only=True))
        for bad in (ids[:-1], ids + ids[:1], ids[:-1] + ['JSONTests.patch121Unexpected()']):
            self.assertFalse(check_patch121({'function_names': bad}))

    def test_exact_wasi_population(self):
        for module in DISCOVERY['wasi_root_functions']:
            names = [n.split('.', 1)[1] for n in DISCOVERY['patch121_function_ids'] if n.startswith(module + '.')]
            log = ''.join('✔ Test ' + n + ' passed after 0.1 seconds.\n' for n in names)
            self.assertTrue(check_wasi_patch121_functions(module, log))
            if names:
                self.assertFalse(check_wasi_patch121_functions(module, log.split('\n', 1)[1]))
            self.assertFalse(check_wasi_patch121_functions(module, log + '✔ Test patch121Unexpected() passed after 0.1 seconds.\n'))


class WASIControls(unittest.TestCase):
    def test_exact_identity_inventory(self):
        for module in DISCOVERY['wasi_root_functions']:
            names=[n.split('.',1)[1] for key in ('dxb_function_ids','dxc_function_ids','dxc0305_function_ids') for n in DISCOVERY[key] if n.startswith(module+'.')]
            text=''.join('✔ Test '+n+' passed after 0.1 seconds.\n' for n in names)
            self.assertTrue(check_wasi_dx_functions(module,text))
            if names:
                self.assertFalse(check_wasi_dx_functions(module,text.split('\n',1)[1]))
                self.assertFalse(check_wasi_dx_functions(module,text+text.split('\n',1)[0]+'\n'))
            self.assertFalse(check_wasi_dx_functions(module,text+'✔ Test dxWaveUnexpected() passed after 0.1 seconds.\n'))
    def test_module_reverification(self):
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d);path=root/'probe.wasm';path.write_bytes(b'\x00asm\x01\x00\x00\x00')
            records=[{'path':'probe.wasm',**module_identity(path)}]
            self.assertEqual(verify_modules(root,records),1)
            path.write_bytes(path.read_bytes()+b'changed')
            with self.assertRaises(ValueError):verify_modules(root,records)
    def test_module_invalid_header(self):
        with tempfile.TemporaryDirectory() as d:
            path=pathlib.Path(d)/'probe.wasm';path.write_bytes(b'\x00'*8)
            with self.assertRaises(ValueError):module_identity(path)


class ConsumerControls(unittest.TestCase):
    def trial(self,mode):
        with tempfile.TemporaryDirectory() as d:
            out=pathlib.Path(d)/'receipt'
            def fake(args,**kw):
                marker=runner.TARGETS.get(args[-1]);return subprocess.CompletedProcess(args,1 if mode=='failure' else 0,(('wrong' if mode=='marker' else marker)+'\n').encode() if marker else b'',b'')
            with mock.patch.object(runner,'collect',return_value={'status':'blocked' if mode=='unsupported' else 'passed'}),mock.patch.object(runner,'snapshot',return_value={'fixed':'bytes'}),mock.patch.object(runner.subprocess,'run',side_effect=fake),contextlib.redirect_stdout(io.StringIO()):code=runner.execute(out)
            return code,json.loads((out/'receipt.json').read_text())
    def test_exact(self):
        code,r=self.trial('ok');self.assertEqual(code,0);self.assertEqual(len(r['commands']),10);self.assertEqual(len(r['markers']),8)
    def test_failure(self):self.assertEqual(self.trial('failure')[0],1)
    def test_marker_failure(self):self.assertEqual(self.trial('marker')[0],1)
    def test_unsupported(self):
        code,r=self.trial('unsupported');self.assertEqual(code,1);self.assertEqual(r['commands'],[])


class CLIControls(unittest.TestCase):
    def test_receipt(self):
        good={'status':'passed','cases':[dict(id=n,passed=True,exit_code=cli.EXPECTED_EXITS[n],expected_exit=cli.EXPECTED_EXITS[n]) for n in cli.CASE_IDS]}
        self.assertTrue(cli.check_receipt(good))
        for change in ('missing','duplicate','wrong-exit','failed'):
            bad=copy.deepcopy(good)
            if change=='missing':bad['cases'].pop()
            elif change=='duplicate':bad['cases'].append(bad['cases'][0])
            elif change=='wrong-exit':bad['cases'][0]['exit_code']=1
            else:bad['cases'][0]['passed']=False
            self.assertFalse(cli.check_receipt(bad))


if __name__=='__main__':unittest.main(verbosity=2)
