#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Synthetic negative controls; no real release download or Swift run inferred."""
import copy
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import verify_public_release as v
import verify_exact_tag as exact


def metadata():
    return {"id":v.RELEASE_ID,"tag_name":v.VERSION,"published_at":v.PUBLISHED,"draft":False,"prerelease":False,
            "assets":[{"id":i,"name":name,"size":size,"digest":"sha256:"+digest,"state":"uploaded","browser_download_url":v.url(name)}
                      for name,(i,size,digest) in v.ASSETS.items()]}

class PublicReleaseTests(unittest.TestCase):
    def test_exact_metadata(self):
        v.validate_release(metadata())
    def test_draft_wrong_tag_and_replaced_assets_hold(self):
        for change in [lambda x:x.update(draft=True),lambda x:x.update(tag_name="1.12.0"),lambda x:x.update(id=1),
                       lambda x:x["assets"].pop(),lambda x:x["assets"].append(x["assets"][0]),
                       lambda x:x["assets"][0].update(id=1),lambda x:x["assets"][0].update(size=1),
                       lambda x:x["assets"][0].update(digest="sha256:"+"0"*64),lambda x:x["assets"][0].update(browser_download_url="https://example.invalid/a")]:
            d=metadata();change(d)
            with self.assertRaises(ValueError):v.validate_release(d)
    def test_sealed_manifest(self):
        manifest=''.join(d+'  '+n+'\n' for n,(_,_,d) in v.ASSETS.items() if n!='SHA256SUMS').encode()
        v.check_manifest(manifest)
        for bad in [manifest+b'0  other\n',manifest+manifest,manifest.replace(b'Swift-JSON-1.12.1',b'Swift-JSON-1.12.0')]:
            with self.assertRaises(ValueError):v.check_manifest(bad)
    def test_incomplete_or_wrong_download_holds(self):
        with tempfile.TemporaryDirectory() as t:
            out=Path(t)/'output'
            with patch.object(v,'read_public',side_effect=[json.dumps(metadata()).encode(),json.dumps(metadata()).encode(),b'wrong']):
                self.assertEqual(v.verify(out)['status'],'HOLD')
            self.assertEqual(json.loads((out/'receipt.json').read_text())['status'],'HOLD')
    def test_canonical_inventory(self):
        self.assertEqual(len(exact.RECIPES),40)
        self.assertEqual(len(exact.PRODUCTS),13)
        self.assertEqual(exact.COMMIT,v.COMMIT)
        self.assertEqual(exact.TREE,v.TREE)
        self.assertEqual(exact.TAG,v.TAG)
        self.assertIn('exact: "1.12.1"',exact.manifest())
        self.assertNotIn('path: "',exact.manifest())

if __name__=='__main__':unittest.main(verbosity=2)
