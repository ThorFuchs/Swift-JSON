#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Independent guide/manifest/route controls; no product execution is inferred."""
import copy
import json
import pathlib
import shutil
import tempfile
import unittest
from unittest import mock
import subprocess
import contextlib
import io

import developer_guide as guide
import developer_guide_graph as graph
import documentation_pages as pages
from build_documentation_site import site_routes, verify_site


class SourceBindings(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=pathlib.Path(self.tmp.name)
        tasks=guide.check()
        shutil.copytree(guide.ROOT/guide.GUIDE,self.root/guide.GUIDE)
        shutil.copytree(guide.ROOT/guide.EXAMPLES,self.root/guide.EXAMPLES,ignore=shutil.ignore_patterns('.build','.swiftpm','Package.resolved'))
        for owner in guide.PRODUCTS:
            p=guide.catalog_path(owner)
            shutil.copytree(guide.ROOT/p,self.root/p)
        self.tasks=tasks

    def edit_registry(self,change):
        p=self.root/guide.GUIDE/'Tasks.json'
        d=json.loads(p.read_bytes());change(d['tasks']);p.write_text(json.dumps(d))

    def test_exact_source_population(self):
        actual=guide.check(self.root)
        registry=json.loads((self.root/guide.GUIDE/'Tasks.json').read_bytes())['tasks']
        self.assertTrue(actual)
        self.assertEqual(len(actual),len(registry))
        self.assertEqual({t['owner'] for t in actual},set(guide.PRODUCTS))
        self.assertEqual(len({t['target'] for t in actual}),len(actual))
        self.assertEqual(len({t['marker'] for t in actual}),len(actual))

    def test_missing_task_rejected(self):
        self.edit_registry(lambda t:t.pop())
        with self.assertRaisesRegex(ValueError,'population'): guide.check(self.root)

    def test_duplicate_task_rejected(self):
        self.edit_registry(lambda t:t.__setitem__(1,t[0]))
        with self.assertRaisesRegex(ValueError,'population'): guide.check(self.root)

    def test_changed_import_rejected(self):
        p=self.root/guide.source_path(self.tasks[0]);p.write_text(p.read_text().replace('import JSON','import JSON\nimport JSONPath',1))
        with self.assertRaisesRegex(ValueError,'imports differ'): guide.check(self.root)

    def test_extra_dependency_rejected(self):
        self.edit_registry(lambda t:t[0]['products'].append('JSONPath'))
        with self.assertRaisesRegex(ValueError,'direct product selection'): guide.check(self.root)

    def test_duplicate_marker_rejected(self):
        t=self.tasks[0];p=self.root/guide.source_path(t);p.write_text(p.read_text()+'print("'+t['marker']+'")\n')
        with self.assertRaisesRegex(ValueError,'marker'): guide.check(self.root)

    def test_extra_source_rejected(self):
        p=self.root/guide.EXAMPLES/'Sources/Extra.swift';p.write_text('import JSON\n')
        with self.assertRaisesRegex(ValueError,'source inventory'): guide.check(self.root)

    def test_missing_source_rejected(self):
        (self.root/guide.source_path(self.tasks[0])).unlink()
        with self.assertRaisesRegex(ValueError,'Missing regular Swift source'): guide.check(self.root)

    def test_symlink_rejected(self):
        p=self.root/guide.source_path(self.tasks[0]);q=self.root/'external.swift';p.rename(q);p.symlink_to(q)
        with self.assertRaisesRegex(ValueError,'Missing regular Swift source'): guide.check(self.root)

    def test_manifest_drift_rejected(self):
        p=self.root/guide.EXAMPLES/'Package.swift';p.write_text(p.read_text()+'// drift\n')
        with self.assertRaisesRegex(ValueError,'manifest differs'): guide.check(self.root)

    def test_doc_fence_drift_rejected(self):
        p=self.root/guide.catalog_path('JSON')/'DeveloperTasks.md';p.write_text(p.read_text().replace('let root =','let changed =',1))
        with self.assertRaisesRegex(ValueError,'guide or manifest differs'): guide.check(self.root)

    def test_uncurated_article_rejected(self):
        p=self.root/guide.catalog_path('JSON')/'JSON.md';p.write_text(p.read_text().replace('<doc:DeveloperTasks>',''))
        with self.assertRaisesRegex(ValueError,'not curated exactly once'): guide.check(self.root)

    def test_missing_product_guide_rejected(self):
        t=self.tasks[0];(self.root/guide.catalog_path(t['owner'])/(t['guide']+'.md')).unlink()
        with self.assertRaisesRegex(ValueError,'Missing underlying product guide'): guide.check(self.root)


class SiteControls(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.site=pathlib.Path(self.tmp.name)
        self.tasks=guide.check()
        (self.site/'index.html').write_text('<!doctype html><title>Fixture</title>')
        (self.site/'developer').mkdir()
        for t in self.tasks:
            for name in ('developertasks',t['guide'].lower()):
                p=self.site/t['owner']/'documentation/documentation'/name/'index.html'
                p.parent.mkdir(parents=True,exist_ok=True);p.write_text('<!doctype html><title>Fixture</title>')
        self.page=self.site/'developer/index.html'
        for name in ('assets/site.css','assets/site.js','assets/favicon.svg','build-info.json'):
            p=self.site/name;p.parent.mkdir(exist_ok=True);p.touch()
        self.build=pages.Build('development','9.9.9')
        self.page.write_text(pages.developer_page(self.build,self.tasks))

    def test_all_task_links_and_ids(self):
        verify_site(self.site)
        page=self.page.read_text()
        for t in self.tasks:
            self.assertEqual(page.count('id="'+t['id']+'"'),1)
            self.assertEqual(page.count('href="#'+t['id']+'"'),1)
            base='href="'+pages.BASE_PATH+'/'+t['owner']+'/documentation/documentation/'
            self.assertIn(base+t['guide'].lower()+'/"',page)
            self.assertIn(base+'developertasks/"',page)

    def test_missing_guide_route_rejected(self):
        t=self.tasks[0]
        (self.site/t['owner']/'documentation/documentation'/t['guide'].lower()/'index.html').unlink()
        with self.assertRaisesRegex(ValueError,'Missing local route'): verify_site(self.site)
        self.build.routes=site_routes(self.site)
        with self.assertRaisesRegex(ValueError,'Missing documentation route'): pages.developer_page(self.build,self.tasks)

    def test_code_and_prose_are_escaped(self):
        page=self.page.read_text()
        self.assertIn('&lt;script&gt;alert(1)&lt;/script&gt;',page)
        self.assertNotIn('<script>',page)
        tasks=copy.deepcopy(self.tasks);tasks[0]['description']='<img src=x onerror=alert(1)>'
        page=pages.developer_page(self.build,tasks)
        self.assertIn('&lt;img src=x onerror=alert(1)&gt;',page)
        self.assertNotIn('<img src=x',page)


class GraphControls(unittest.TestCase):
    def fixture(self):
        return {'metadata':{'generator':'original','formatVersion':{'major':0,'minor':6,'patch':0}},'module':{'name':'JSON'},
                'symbols':[{'identifier':{'precise':'s:one'},'kind':{'identifier':'swift.func'},'location':{'uri':'Sources/JSON/F.swift','position':{'line':1,'character':0}},'docComment':{'lines':[{'text':'Before'}]},'accessLevel':'public','declarationFragments':[{'spelling':'func f() throws'}]}],
                'relationships':[{'source':'s:one','target':'s:other','kind':'memberOf'}]}

    def test_doc_only_change_is_ignored(self):
        a=self.fixture();b=copy.deepcopy(a);b['metadata']['generator']='other';b['symbols'][0]['docComment']['lines'][0]['text']='After';b['symbols'][0]['location']['position']['line']=99
        self.assertEqual(graph.project(a),graph.project(b))

    def test_signature_change_is_visible(self):
        a=self.fixture();b=copy.deepcopy(a);b['symbols'][0]['declarationFragments'][0]['spelling']='func f()'
        self.assertNotEqual(graph.project(a),graph.project(b))

    def test_relationship_change_is_visible(self):
        a=self.fixture();b=copy.deepcopy(a);b['relationships'][0]['target']='s:new'
        self.assertNotEqual(graph.project(a),graph.project(b))

    def test_source_owner_change_is_visible(self):
        a=self.fixture();b=copy.deepcopy(a);b['symbols'][0]['location']['uri']='Sources/JSON/Other.swift'
        self.assertNotEqual(graph.project(a),graph.project(b))

    def test_availability_change_is_visible(self):
        a=self.fixture();b=copy.deepcopy(a);b['symbols'][0]['availability']=[{'domain':'macOS','introduced':{'major':27}}]
        self.assertNotEqual(graph.project(a),graph.project(b))

    def test_duplicate_identity_is_rejected(self):
        a=self.fixture()
        with self.assertRaisesRegex(ValueError,'Duplicate graph symbol'): graph.inventory({'a':a,'b':a})


class ExecutionControls(unittest.TestCase):
    # Simulated runner controls, not a product execution pass.
    def run_case(self, mode):
        import qualify_developer_guide as runner
        tasks=guide.check()
        by_target={t['target']:t['marker'] for t in tasks}
        with tempfile.TemporaryDirectory() as d:
            out=pathlib.Path(d)/'receipt'
            def fake(args, **kw):
                is_run=args[1]=='run'
                value=(by_target[args[-1]]+'\n').encode() if is_run else b''
                if mode=='bad-marker' and is_run: value=b'wrong\n'
                return subprocess.CompletedProcess(args,1 if mode=='build-failure' else 0,value,b'')
            env={'status':'blocked' if mode=='unsupported' else 'passed'}
            with mock.patch.object(runner,'collect',return_value=env), mock.patch.object(runner,'snapshot',return_value={'file':'fixed'}), mock.patch.object(runner.subprocess,'run',side_effect=fake), contextlib.redirect_stdout(io.StringIO()):
                code=runner.execute(out)
            return code,json.loads((out/'receipt.json').read_text())

    def test_exact_marker_population_in_mock_runner(self):
        code,r=self.run_case('ok')
        self.assertEqual(code,0)
        tasks=guide.check()
        # One build plus one run per task in each of Debug and Release.
        self.assertEqual(len(r['commands']),2*len(tasks)+2)
        self.assertEqual(len(r['markers']),2*len(tasks))

    def test_wrong_marker_holds(self):
        code,r=self.run_case('bad-marker')
        self.assertEqual((code,r['status'],len(r['markers'])),(1,'HOLD',0))

    def test_build_failure_holds(self):
        code,r=self.run_case('build-failure')
        self.assertEqual((code,r['status'],len(r['commands'])),(1,'HOLD',1))

    def test_unsupported_host_holds_without_build(self):
        code,r=self.run_case('unsupported')
        self.assertEqual((code,r['status'],len(r['commands'])),(1,'HOLD',0))


if __name__=='__main__':
    unittest.main(verbosity=2)
