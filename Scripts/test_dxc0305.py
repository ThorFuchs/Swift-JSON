#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Synthetic guide, WASI module and consumer receipt negative controls."""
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
from wasm_support import module_identity, verify_modules


# The 1.x additive public-graph guards were retired for 2.0 (#180): 2.0 changes the public API on purpose.

class GuideControls(unittest.TestCase):
    def test_source_bindings(self):
        guide=(graph.ROOT/'Documentation/DeveloperGuide/CompleteOperations.md').read_text()
        for name,module,article in [('DXCCompleteTransform','JSONTransform','CompleteCollection'),('DXCCompleteStreaming','JSONStreaming','CompleteCollection'),('DXCRenderingPresets','JSONRendering','RenderingPresets')]:
            s=(runner.PACKAGE/'Sources'/name/'main.swift').read_text();fence='```swift\n'+s+'```'
            self.assertEqual(guide.count(fence),1);doc=graph.ROOT/'Sources'/module/'Documentation.docc'
            self.assertEqual((doc/(article+'.md')).read_text().count(fence),1)
            self.assertEqual((doc/(module+'.md')).read_text().count('- <doc:'+article+'>'),1)


class WASIControls(unittest.TestCase):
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
