#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Synthetic C graph/discovery/runner controls. No compiler or runtime claim."""
import contextlib
import copy
import io
import json
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock
import dxc_graph as graph
import qualify_dxc as runner
from test_discovery import DISCOVERY, check_dxc


class GraphControls(unittest.TestCase):
    def setUp(self):
        self.spec=json.loads(graph.SPEC.read_text())
        self.graphs={}
        for a in self.spec['additions']:
            g=self.graphs.setdefault(a['graph'],{'module':{'name':a['graph'].split('.')[0]},'metadata':{'generator':'fixture'},'symbols':[],'relationships':[]})
            fragments=[{'kind':'text','spelling':a['declaration']}] + [{'kind':'typeIdentifier','preciseIdentifier':v,'spelling':''} for v in a['type_ids']]
            s={'identifier':{'precise':a['precise']},'kind':{'identifier':a['kind']},'accessLevel':'public','location':{'uri':a['source']},'pathComponents':a['path'],'names':{'title':a['path'][-1]},'docComment':{'lines':[{'text':'fixture'}]},'declarationFragments':fragments}
            if a['function_signature'] is not None:s['functionSignature']=a['function_signature']
            if a['swift_extension'] is not None:s['swiftExtension']=a['swift_extension']
            g['symbols'].append(s)
        for item in self.spec['relationships']:
            self.graphs[item['graph']]['relationships'].append(item['relationship'])
        self.old={'identifier':{'precise':'fixture:old'},'kind':{'identifier':'swift.struct'},'accessLevel':'public','location':{'uri':'Sources/JSON/Old.swift'},'pathComponents':['Old']}
        self.graphs['JSON.symbols.json']['symbols'].append(self.old)
    def run_graph(self):return graph.strip_c(self.graphs,self.spec)
    def first(self):return self.graphs['JSON.symbols.json']['symbols'][0]
    def test_exact_additions_and_retained_records(self):
        reduced,r=self.run_graph();self.assertEqual(len(r['additions']),40);self.assertEqual(r['relationships'],41)
        self.assertEqual(reduced['JSON.symbols.json']['symbols'],[self.old]);self.assertEqual(sum(len(g['symbols']) for g in reduced.values()),1)
    def test_native_classifier_keyword_fragment_remains_exact(self):
        symbol = next(s for s in self.graphs['JSON.symbols.json']['symbols']
                      if s['pathComponents'] == ['JSONStructuredDiagnostic', 'classify(_:includeLocation:limits:)'])
        symbol['functionSignature'] = copy.deepcopy(symbol['functionSignature'])
        fragments = symbol['functionSignature']['parameters'][0]['declarationFragments']
        self.assertEqual(fragments[1:4], [{'kind': 'text', 'spelling': ': '},
                                        {'kind': 'keyword', 'spelling': 'any'},
                                        {'kind': 'text', 'spelling': ' '}])
        fragments[1:4] = [{'kind': 'text', 'spelling': ': any '}]
        with self.assertRaisesRegex(ValueError, 'C signature metadata changed: JSONStructuredDiagnostic.classify'):
            self.run_graph()

    def test_raw_catalog_graphs_survive_red_guard_and_reject_corruption(self):
        import build_documentation as doc
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            incoming, output = root / 'incoming', root / 'handoff'
            incoming.mkdir()
            self.first()['identifier']['precise'] = 'wrong'
            for name, data in self.graphs.items():
                (incoming / name).write_text(json.dumps(data, indent=2) + '\n')
            records = doc.preserve_catalog_graphs(incoming, output)
            with self.assertRaises(ValueError):
                self.run_graph()
            for name in self.graphs:
                product = self.graphs[name]['module']['name']
                saved = output / 'symbols' / product / name
                self.assertEqual(saved.read_bytes(), (incoming / name).read_bytes())
            graphs, selected, count = doc.verified_catalog_graphs(output, 'JSON', records['JSON'])
            self.assertGreater(count, 0)
            (graphs / selected[0]).write_bytes(b'changed')
            with self.assertRaisesRegex(ValueError, 'Preserved symbol graph bytes differ'):
                doc.verified_catalog_graphs(output, 'JSON', records['JSON'])

    def test_missing(self):
        self.graphs['JSON.symbols.json']['symbols'].remove(self.first())
        with self.assertRaises(ValueError):self.run_graph()
    def test_signature(self):
        self.first()['declarationFragments'][0]['spelling']+='?'
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_precise(self):
        self.first()['identifier']['precise']='wrong'
        with self.assertRaises(ValueError):self.run_graph()
    def test_relocated(self):
        self.first()['location']['uri']='Sources/JSON/Wrong.swift'
        with self.assertRaises(ValueError):self.run_graph()
    def test_availability(self):
        self.first()['availability']=[{'domain':'macOS','introduced':{'major':27}}]
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_type(self):
        self.first()['declarationFragments'].append({'kind':'typeIdentifier','preciseIdentifier':'wrong','spelling':''})
        with self.assertRaises(ValueError):self.run_graph()
    def test_wrong_relationship(self):
        self.graphs['JSON.symbols.json']['relationships'].append({'kind':'conformsTo','source':self.first()['identifier']['precise'],'target':'wrong'})
        with self.assertRaises(ValueError):self.run_graph()
    def test_duplicate_identity(self):
        self.graphs['JSON.symbols.json']['symbols'].append(copy.deepcopy(self.first()))
        with self.assertRaises(ValueError):self.run_graph()
    def test_unadmitted_extra_not_stripped(self):
        extra=copy.deepcopy(self.old);extra['identifier']['precise']='fixture:unexpected';extra['pathComponents']=['Unexpected']
        self.graphs['JSON.symbols.json']['symbols'].append(extra)
        reduced,_=self.run_graph()
        self.assertIn(extra,reduced['JSON.symbols.json']['symbols']) # retained B/A verifier must refuse it
    def test_missing_conformance(self):
        self.graphs['JSON.symbols.json']['relationships'].pop(next(i for i,r in enumerate(self.graphs['JSON.symbols.json']['relationships']) if r['kind']=='conformsTo'))
        with self.assertRaises(ValueError):self.run_graph()


class GuideControls(unittest.TestCase):
    def test_examples_are_source_bound(self):
        root=graph.ROOT
        guide=(root/'Documentation/DeveloperGuide/LocationsAndDiagnostics.md').read_text()
        for name,catalog in [('DXCCore','JSON'),('DXCPath','JSONPath'),('DXCSchema',None)]:
            source=(root/'Examples/DXCConsumer/Sources'/name/'main.swift').read_text()
            self.assertEqual(guide.count('```swift\n'+source+'```'),1)
            if catalog:
                doc=root/'Sources'/catalog/'Documentation.docc'
                self.assertEqual((doc/'LocationInterop.md').read_text().count('```swift\n'+source+'```'),1)
                self.assertEqual((doc/(catalog+'.md')).read_text().count('- <doc:LocationInterop>'),1)


class DiscoveryControls(unittest.TestCase):
    def test_exact(self):self.assertTrue(check_dxc({'function_names':DISCOVERY['dxc_function_ids']}))
    def test_missing_duplicate_unexpected(self):
        ids=DISCOVERY['dxc_function_ids']
        for bad in (ids[:-1],ids+ids[:1],ids[:-1]+['JSONTests.dxcUnexpected()']):
            self.assertFalse(check_dxc({'function_names':bad}))
    def test_shared(self):self.assertTrue(check_dxc({'function_names':[x for x in DISCOVERY['dxc_function_ids'] if '.dxcShared' in x]},shared=True))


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
        code,r=self.trial('ok');self.assertEqual(code,0);self.assertEqual(len(r['commands']),18);self.assertEqual(len(r['markers']),16)
    def test_failure(self):self.assertEqual(self.trial('failure')[0],1)
    def test_marker_failure(self):self.assertEqual(self.trial('marker')[0],1)
    def test_unsupported(self):
        code,r=self.trial('unsupported');self.assertEqual(code,1);self.assertEqual(r['commands'],[])


if __name__=='__main__':unittest.main(verbosity=2)
