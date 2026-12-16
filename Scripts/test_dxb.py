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


# The 1.x additive public-graph guards were retired for 2.0 (#180): 2.0 changes the public API on purpose.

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
