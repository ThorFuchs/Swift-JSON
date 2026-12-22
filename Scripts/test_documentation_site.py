#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Regress the guide navigator's runtime fetch contract, beyond static HTML links."""
import json
import hashlib
import os
import re
import pathlib
import shutil
import sys
import tempfile
import unittest
from unittest import mock

import documentation_gallery as gallery
import documentation_pages as pages
import documentation_release
from build_documentation_site import (PRODUCTS, guide_titles, install_guide_navigation_index, keep_routes,
                                      observed_release, read_routes, source_version, verify_identity,
                                      verify_navigation_indexes, verify_site)
from documentation_release import (API_URL, MAX_METADATA_BYTES, REPOSITORY,
                                   decode_metadata, fetch_metadata, fetch_tag_commit, load_commit,
                                   load_metadata, release_metadata, verify_deployable)

COMMIT = '2b24f47e7405821240cf8dfc66b840c9a7f8efa5'


def gallery_record(version='9.9.9'):
    """The record of a passing gallery run, from the reviewed outputs, without a compiler."""
    registry = gallery.load()
    source = lambda target: (gallery.GALLERY / 'Sources' / target / 'main.swift').read_text()
    return {'version': version,
            'programs': {p['target']: {'source': source(p['target']), 'output': gallery.expected(p['target'], version),
                                       'source_sha256': ''} for p in registry['programs']},
            'commands': [dict(c, command='swift-json', output=gallery.expected(c['id'], version)) for c in registry['commands']],
            'inputs': {p.name: p.read_text() for p in (gallery.GALLERY / 'Inputs').iterdir()}}


def build(channel='development', version='9.9.9', commit=COMMIT, release=None, **changes):
    values = dict(gallery=gallery_record(version), modules={p: [('guide', 'Guide')] for p in PRODUCTS}, tasks=25)
    return pages.Build(channel, version, commit, release, **dict(values, **changes))


def landing(commit=None, release=None):
    return pages.landing(build(commit=commit, release=release))


class GuideNavigationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.site = pathlib.Path(self.directory.name)
        for product in PRODUCTS:
            root = self.site / product
            routes = ['/documentation/' + product.lower(), '/documentation/documentation/guide']
            for route in routes:
                page = root / route.lstrip('/') / 'index.html'
                page.parent.mkdir(parents=True)
                page.write_text('<!doctype html><title>Fixture</title>')
            index = {'includedArchiveIdentifiers': ['org.swift-json.' + product],
                     'interfaceLanguages': {'swift': [
                         {'title': product, 'type': 'module', 'path': routes[0], 'children': [
                             {'title': 'Guide', 'type': 'article', 'path': routes[1]}]}]}}
            path = root / 'index/index.json'
            path.parent.mkdir()
            path.write_text(json.dumps(index) + '\n')
            install_guide_navigation_index(root, product)
        self.native = self.site / 'JSON/index/index.json'
        self.alias = self.site / 'JSON/index/documentation/index.json'

    def mutate_native(self, mutate):
        index = json.loads(self.native.read_text())
        mutate(index)
        self.native.write_text(json.dumps(index))
        self.alias.write_bytes(self.native.read_bytes())

    def test_all_catalogs_keep_native_bytes_and_existing_files(self):
        before = {p.relative_to(self.site): p.read_bytes() for p in self.site.rglob('*') if p.is_file()}
        self.assertEqual(guide_titles(self.site / 'JSON', 'JSON'), [('guide', 'Guide')])
        records = verify_navigation_indexes(self.site)
        self.assertEqual({r['product'] for r in records}, set(PRODUCTS))
        for product in PRODUCTS:
            install_guide_navigation_index(self.site / product, product)
            self.assertEqual((self.site / product / 'index/index.json').read_bytes(),
                             (self.site / product / 'index/documentation/index.json').read_bytes())
        self.assertEqual(before, {p.relative_to(self.site): p.read_bytes()
                                  for p in self.site.rglob('*') if p.is_file()})

    def test_missing_native_index_rejected(self):
        self.native.unlink()
        with self.assertRaises(FileNotFoundError):
            verify_navigation_indexes(self.site)

    def test_malformed_native_index_rejected(self):
        self.native.write_text('{broken')
        with self.assertRaises(json.JSONDecodeError):
            install_guide_navigation_index(self.site / 'JSON', 'JSON')

    def test_foreign_catalog_rejected_even_with_equal_alias(self):
        self.mutate_native(lambda x: x.update(includedArchiveIdentifiers=['org.swift-json.JSONSchema']))
        with self.assertRaisesRegex(ValueError, 'catalog differs'):
            verify_navigation_indexes(self.site)

    def test_wrong_swift_root_rejected(self):
        self.mutate_native(lambda x: x['interfaceLanguages'].update(swift=[]))
        with self.assertRaisesRegex(ValueError, 'Swift navigation root'):
            verify_navigation_indexes(self.site)

    def test_missing_guide_index_fails_despite_valid_html(self):
        self.alias.unlink()
        self.assertEqual(verify_site(self.site), 0)  # The old static check missed this defect.
        with self.assertRaises(FileNotFoundError):
            verify_navigation_indexes(self.site)

    def test_stale_alias_rejected_even_when_json_is_equivalent(self):
        self.alias.write_text(json.dumps(json.loads(self.native.read_text()), indent=2))
        with self.assertRaisesRegex(ValueError, 'differs from native bytes'):
            verify_navigation_indexes(self.site)

    def test_other_products_alias_rejected(self):
        self.alias.write_bytes((self.site / 'JSONSchema/index/index.json').read_bytes())
        with self.assertRaisesRegex(ValueError, 'differs from native bytes'):
            verify_navigation_indexes(self.site)

    def test_missing_indexed_route_rejected(self):
        (self.site / 'JSON/documentation/documentation/guide/index.html').unlink()
        with self.assertRaisesRegex(ValueError, 'Missing or escaping navigation route'):
            verify_navigation_indexes(self.site)

    def test_guide_missing_from_index_rejected(self):
        self.mutate_native(lambda x: x['interfaceLanguages']['swift'][0].update(children=[]))
        with self.assertRaisesRegex(ValueError, 'Missing authored guides'):
            verify_navigation_indexes(self.site)

    def test_escaping_indexed_route_rejected(self):
        self.mutate_native(lambda x: x['interfaceLanguages']['swift'][0]['children'][0].update(
            path='/documentation/../../outside'))
        with self.assertRaisesRegex(ValueError, 'Missing or escaping navigation route'):
            verify_navigation_indexes(self.site)

    def test_symlink_alias_rejected(self):
        self.alias.unlink()
        self.alias.symlink_to(self.native)
        with self.assertRaisesRegex(ValueError, 'differs from native bytes'):
            verify_navigation_indexes(self.site)
        with self.assertRaisesRegex(ValueError, 'Symlink guide navigation index'):
            install_guide_navigation_index(self.site / 'JSON', 'JSON')


class ReleaseMetadataTests(unittest.TestCase):
    def fixture(self, tag='2.4.6'):
        name = 'Swift-JSON-' + tag.removeprefix('v') + '-DocC.tar.gz'
        return {'id': 42, 'tag_name': tag, 'html_url': REPOSITORY + '/releases/tag/' + tag,
                'draft': False, 'prerelease': False, 'published_at': '2026-10-29T09:00:00Z',
                'assets': [{'name': name, 'state': 'uploaded', 'size': 1024,
                            'browser_download_url': REPOSITORY + '/releases/download/' + tag + '/' + name}]}

    def test_observed_version_changes_links_without_source_edits(self):
        for tag in ('2.4.6', 'v3.2.1'):
            with self.subTest(tag=tag):
                release = release_metadata(self.fixture(tag))
                page = landing(None, release)
                self.assertIn('>' + tag.removeprefix('v') + '</a>', page)
                self.assertIn(release['release_url'], page)
                self.assertIn(release['documentation_url'], page)
                self.assertNotIn('/releases/latest', page)

    def test_draft_prerelease_and_unpublished_metadata_rejected(self):
        for field, value in (('draft', True), ('prerelease', True), ('published_at', None), ('draft', None), ('id', True)):
            with self.subTest(field=field, value=value):
                data = self.fixture()
                data[field] = value
                with self.assertRaisesRegex(ValueError, 'published'):
                    release_metadata(data)

    def test_untrusted_tags_and_foreign_release_urls_rejected(self):
        for tag in ('2.4.6-rc.1', 'latest', '../escape', '<script>', '02.4.6'):
            with self.subTest(tag=tag), self.assertRaisesRegex(ValueError, 'stable semantic version'):
                release_metadata(self.fixture(tag))
        data = self.fixture()
        data['html_url'] = 'https://example.com/releases/tag/2.4.6'
        with self.assertRaisesRegex(ValueError, 'this repository'):
            release_metadata(data)

    def test_missing_docc_asset_keeps_tagged_source_without_fabricated_download(self):
        data = self.fixture()
        data['assets'] = []
        release = release_metadata(data)
        self.assertIsNone(release['documentation_url'])
        page = landing(None, release)
        self.assertIn(release['release_url'], page)
        self.assertNotIn('compiled DocC catalogs', page)
        self.assertNotIn('/releases/download/', page)

    def test_ambiguous_unavailable_or_foreign_asset_rejected(self):
        data = self.fixture()
        data['assets'] *= 2
        with self.assertRaisesRegex(ValueError, 'Ambiguous'):
            release_metadata(data)
        for field, value in (('state', 'new'), ('size', 0), ('browser_download_url', 'https://example.com/a.tar.gz')):
            data = self.fixture()
            data['assets'][0][field] = value
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'unavailable or has a foreign URL'):
                release_metadata(data)

    def test_snapshot_replay_has_exact_digest_and_finite_input(self):
        raw = (json.dumps(self.fixture(), indent=2) + '\n').encode()
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'release.json'
            path.write_bytes(raw)
            self.assertEqual(load_metadata(path), decode_metadata(raw))
        self.assertEqual(decode_metadata(raw)['metadata_sha256'], hashlib.sha256(raw).hexdigest())
        with self.assertRaisesRegex(ValueError, '2 MiB'):
            decode_metadata(b' ' * (MAX_METADATA_BYTES + 1))
        with self.assertRaises(json.JSONDecodeError):
            decode_metadata(b'{malformed')

    def test_fetch_is_bounded_and_records_actual_response(self):
        raw = json.dumps(self.fixture()).encode()
        response = mock.MagicMock(status=200, url=API_URL)
        response.__enter__.return_value = response
        response.read.return_value = raw
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'snapshot.json'
            with mock.patch.dict(os.environ, {'GITHUB_TOKEN': 'test-read-token'}, clear=True), \
                    mock.patch('documentation_release.urllib.request.build_opener') as opener:
                opener.return_value.open.return_value = response
                result = fetch_metadata(path)
                request = opener.return_value.open.call_args.args[0]
                self.assertEqual(request.full_url, API_URL)
                self.assertEqual(request.get_method(), 'GET')
                self.assertEqual(request.get_header('Authorization'), 'Bearer test-read-token')
                self.assertEqual(opener.return_value.open.call_args.kwargs, {'timeout': 30})
            response.read.assert_called_once_with(MAX_METADATA_BYTES + 1)
            self.assertEqual(path.read_bytes(), raw)
            self.assertEqual(result, load_metadata(path))

    def test_api_failure_never_overwrites_snapshot_with_stale_or_partial_success(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'snapshot.json'
            path.write_bytes(b'preserved previous input')
            with mock.patch('documentation_release.urllib.request.build_opener') as opener:
                opener.return_value.open.side_effect = OSError('HTTP unavailable')
                with self.assertRaises(OSError):
                    fetch_metadata(path)
            self.assertEqual(path.read_bytes(), b'preserved previous input')

    def test_only_unconfigured_local_preview_can_omit_metadata(self):
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertIsNone(observed_release())
        with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': 'true'}, clear=True):
            with self.assertRaisesRegex(ValueError, 'requires an observed'):
                observed_release()
        with tempfile.TemporaryDirectory() as directory:
            with mock.patch.dict(os.environ, {'SWIFT_JSON_RELEASE_METADATA': str(pathlib.Path(directory) / 'missing.json')}, clear=True):
                with self.assertRaises(FileNotFoundError):
                    observed_release()

    def test_source_version_is_independent_of_observed_release(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'Sources/JSONCLIEngine/CLIReleaseVersion.swift'
            path.parent.mkdir(parents=True)
            path.write_text('package enum CLIReleaseVersion {\n    package static let value = "9.8.0-dev"\n}\n')
            with mock.patch('build_documentation_site.ROOT', pathlib.Path(directory)):
                self.assertEqual(source_version(), '9.8.0-dev')
                path.write_text('no version declaration')
                with self.assertRaisesRegex(ValueError, 'Missing or ambiguous'):
                    source_version()


class PublishTests(unittest.TestCase):
    """The checks right before a deployment."""
    def setUp(self):
        self.release = {'release_id': 42, 'tag': '2.4.6', 'version': '2.4.6'}
        self.receipt = {'status': 'passed', 'channel': 'stable', 'environment': {'status': 'passed'},
                        'latest_release': dict(self.release), 'source_commit': COMMIT}

    def test_current_release_at_its_tag_commit_is_accepted(self):
        verify_deployable(self.receipt, self.release, COMMIT)

    def test_superseded_moved_candidate_failed_and_local_builds_are_refused(self):
        newer = dict(self.release, release_id=43, tag='2.5.0')
        cases = [('superseded', {}, newer, COMMIT), ('moved', {}, self.release, 'f' * 40),
                 ('Only a passed', {'channel': 'development'}, self.release, COMMIT),
                 ('Only a passed', {'status': 'failed'}, self.release, COMMIT),
                 ('local preview', {'environment': {'status': 'blocked'}}, self.release, COMMIT)]
        for message, change, release, commit in cases:
            with self.subTest(message=message, change=change), self.assertRaisesRegex(ValueError, message):
                verify_deployable(dict(self.receipt, **change), release, commit)

    def test_recheck_observes_drafts_and_prereleases_again(self):
        for field in ('draft', 'prerelease'):
            data = dict(ReleaseMetadataTests().fixture(), **{field: True})
            with tempfile.TemporaryDirectory() as directory:
                path = pathlib.Path(directory) / 'receipt.json'
                path.write_text(json.dumps(self.receipt))
                with mock.patch('documentation_release.get', return_value=json.dumps(data).encode()):
                    with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'published'):
                        documentation_release.recheck(path)

    def test_tag_commit_follows_annotated_tags_and_rejects_other_answers(self):
        ref = lambda kind, sha, name='2.4.6': json.dumps({'ref': 'refs/tags/' + name, 'object': {'type': kind, 'sha': sha}}).encode()
        with mock.patch('documentation_release.get') as get:
            get.side_effect = [ref('commit', COMMIT)]
            self.assertEqual(fetch_tag_commit('2.4.6'), COMMIT)
            get.side_effect = [ref('tag', 'a' * 40), json.dumps({'object': {'type': 'commit', 'sha': COMMIT}}).encode()]
            self.assertEqual(fetch_tag_commit('2.4.6'), COMMIT)
            for answer, message in ((ref('commit', COMMIT, '2.4.7'), 'another tag'), (ref('tree', COMMIT), 'does not name a commit'),
                                    (ref('commit', 'main'), 'full commit SHA')):
                get.side_effect = [answer]
                with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                    fetch_tag_commit('2.4.6')

    def test_commit_snapshot_must_belong_to_the_release(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / 'commit.json'
            path.write_text(json.dumps({'tag': '2.4.6', 'commit': COMMIT}))
            self.assertEqual(load_commit(path, '2.4.6'), COMMIT)
            with self.assertRaisesRegex(ValueError, 'another release'):
                load_commit(path, '2.4.7')


class PageTests(unittest.TestCase):
    release = {'release_id': 1, 'tag': '9.9.9', 'version': '9.9.9', 'published_at': '2026-10-29T09:00:00Z',
               'release_url': REPOSITORY + '/releases/tag/9.9.9', 'documentation_url': None}

    def test_channels_are_labeled_and_install_what_they_document(self):
        stable = pages.landing(build('stable', release=self.release))
        self.assertIn('from: &quot;9.9.9&quot;', stable)
        self.assertNotIn('preview-banner', stable)
        self.assertNotIn('unreleased', stable)
        preview = pages.landing(build(release=self.release))
        self.assertIn('class="preview-banner"', preview)
        self.assertIn('revision: &quot;' + COMMIT + '&quot;', preview)
        self.assertNotIn('from: &quot;', preview)
        with self.assertRaisesRegex(ValueError, 'its own release'):
            build('stable', version='9.9.10', release=self.release)
        with self.assertRaisesRegex(ValueError, 'its own release'):
            build('stable', commit=None, release=self.release)

    def test_missing_route_module_output_and_example_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'Missing documentation route'):
            pages.landing(build(routes=set()))
        with self.assertRaisesRegex(ValueError, 'without exactly one navigation entry: JSONNew'):
            pages.landing(build(modules={'JSONNew': []}))
        record = gallery_record()
        record['programs']['PatchApply']['output'] = 'amount: 1'
        with self.assertRaisesRegex(ValueError, 'not in the observed output'):
            pages.landing(build(gallery=record))
        record = gallery_record()
        record['inputs']['forgotten.json'] = '{}'
        with self.assertRaisesRegex(ValueError, 'missing from the page: forgotten.json'):
            pages.landing(build(gallery=record))
        with self.assertRaisesRegex(ValueError, 'Unknown placeholder'):
            pages.substitute('{{typo}}', {}.get)

    def test_ids_are_unique_and_copy_buttons_and_fragments_have_targets(self):
        page = pages.landing(build())
        ids = re.findall(r' id="([^"]+)"', page)
        self.assertEqual(len(ids), len(set(ids)))
        targets = re.findall(r'data-copy="([^"]+)"', page) + re.findall(r'href="(?:/Swift-JSON/)?#([^"]+)"', page)
        self.assertGreater(len(targets), 20)
        self.assertEqual(set(targets) - set(ids), set())

    def test_outputs_and_titles_are_escaped(self):
        record = gallery_record()
        record['commands'][0]['output'] = '<script>alert(1)</script>'
        page = pages.landing(build(gallery=record, modules={'JSON': [('guide', '<b>Guide</b>')]}))
        self.assertIn('&lt;script&gt;alert(1)', page)
        self.assertIn('&lt;b&gt;Guide', page)
        self.assertNotIn('<b>Guide', page)

    def test_published_routes_survive_or_redirect(self):
        kept, _ = read_routes()
        for route in ('JSON/documentation/json/', 'JSON/documentation/documentation/exactvaluesandcoding/', 'developer/',
                      'JSONSchema/documentation/jsonschema/', 'JSONStreaming/documentation/documentation/completionandbackpressure/'):
            self.assertIn(route, kept)
        with tempfile.TemporaryDirectory() as directory:
            site, routes = pathlib.Path(directory) / 'site', pathlib.Path(directory) / 'routes.txt'
            (site / 'new').mkdir(parents=True)
            (site / 'new/index.html').write_text('new')
            routes.write_text('new/\nold/\n')
            with self.assertRaisesRegex(ValueError, 'missing: old/'):
                keep_routes(site, routes)
            routes.write_text('new/\nold/ -> new/\n')
            keep_routes(site, routes)
            self.assertIn('url=/Swift-JSON/new/"', (site / 'old/index.html').read_text())
            self.assertEqual(verify_site(site), 1)
            routes.write_text('older/ -> gone/\n')
            with self.assertRaisesRegex(ValueError, 'has no target'):
                keep_routes(site, routes)


class IdentityTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.site = pathlib.Path(directory.name)
        self.build = build('stable', release=PageTests.release)
        self.doc = self.site / 'JSON/documentation/json/index.html'
        self.data = self.site / 'JSON/data/json.json'
        for path in (self.doc, self.data):
            path.parent.mkdir(parents=True)
        self.doc.write_text('<!doctype html><body data-color-scheme="auto"><div id="app"></div></body>')
        self.data.write_text(json.dumps({'metadata': {'remoteSource': {
            'fileName': 'JSON.swift', 'url': f'{REPOSITORY}/blob/{COMMIT}/Sources/JSON/JSON.swift#L1'}}}))
        pages.dress_catalog(self.site / 'JSON', self.build)
        (self.site / 'index.html').write_text(pages.landing(self.build))
        self.info = {'channel': 'stable', 'source_version': '9.9.9', 'source_commit': COMMIT, 'catalogs': ['JSON']}
        self.write_info()

    def write_info(self, **changes):
        (self.site / 'build-info.json').write_text(json.dumps(dict(self.info, **changes)))

    def test_header_sits_above_docc_and_links_back(self):
        text = self.doc.read_text()
        self.assertLess(text.index('<template id="custom-header">'), text.index('<div id="app">'))
        self.assertIn('href="/Swift-JSON/#reference"', text)
        self.assertEqual(verify_identity(self.site, self.build), 1)
        with self.assertRaisesRegex(ValueError, 'already has'):
            pages.dress_catalog(self.site / 'JSON', self.build)

    def test_stale_version_metadata_is_rejected_everywhere(self):
        for change in ({'channel': 'development'}, {'source_version': '9.9.8'}, {'source_commit': 'f' * 40}):
            self.write_info(**change)
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'build-info'):
                verify_identity(self.site, self.build)
        self.write_info()
        for path, old, new, message in (
                (self.site / 'index.html', 'docs:version" content="9.9.9', 'docs:version" content="9.9.8', 'landing page'),
                (self.doc, 'Documentation for 9.9.9', 'Documentation for 9.9.8', 'Stale version'),
                (self.data, COMMIT, 'f' * 40, 'another commit')):
            text = path.read_text()
            self.assertIn(old, text)
            path.write_text(text.replace(old, new))
            with self.subTest(path=path.name), self.assertRaisesRegex(ValueError, message):
                verify_identity(self.site, self.build)
            path.write_text(text)
        self.data.write_text('{}')
        with self.assertRaisesRegex(ValueError, 'no source links'):
            verify_identity(self.site, self.build)


class GalleryTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.gallery = pathlib.Path(directory.name) / 'Gallery'
        shutil.copytree(gallery.GALLERY, self.gallery, ignore=shutil.ignore_patterns('.build', '.swiftpm'))

    def test_output_drift_is_rejected_and_a_release_can_keep_its_own(self):
        output = gallery.expected('SchemaDiagnostics', '9.9.9')
        gallery.compare('SchemaDiagnostics', output, '9.9.9', self.gallery)
        changed = output.replace('/currency', '/amount')
        with self.assertRaisesRegex(ValueError, 'output differs: SchemaDiagnostics'):
            gallery.compare('SchemaDiagnostics', changed, '9.9.9', self.gallery)
        (self.gallery / 'Expected/9.9.8').mkdir()
        (self.gallery / 'Expected/9.9.8/SchemaDiagnostics.txt').write_text(changed)
        gallery.compare('SchemaDiagnostics', changed, '9.9.8', self.gallery)

    def test_registry_must_match_programs_inputs_and_outputs(self):
        gallery.load(self.gallery)
        for path, message in (('Expected/PatchApply.txt', 'outputs differ'), ('Inputs/order.json', 'inputs differ')):
            data = (self.gallery / path).read_bytes()
            (self.gallery / path).unlink()
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, message):
                gallery.load(self.gallery)
            (self.gallery / path).write_bytes(data)
        source = self.gallery / 'Sources/PatchApply/main.swift'
        source.write_text(source.read_text().replace('order.patch.json', 'other.json'))
        with self.assertRaisesRegex(ValueError, 'other inputs'):
            gallery.load(self.gallery)


class ReleaseGuideTests(unittest.TestCase):
    def test_release_examples_reject_drift_and_missing_or_duplicate_fences(self):
        import re
        import documentation_catalog as catalog
        blocks = re.findall(r'```swift\n(.*?)\n```', (catalog.ROOT / 'README.md').read_text(), re.S)
        catalog.verify_release_guide_examples(blocks)
        for path, marker in catalog.RELEASE_GUIDE_EXAMPLES.items():
            selected = next(block for block in blocks if marker in block)
            with self.subTest(path=path):
                for changed in ([block for block in blocks if block != selected],
                                blocks + [selected],
                                [block + '\n// drift' if block == selected else block for block in blocks]):
                    with self.assertRaises(ValueError):
                        catalog.verify_release_guide_examples(changed)

    def test_curated_articles_reject_missing_and_orphaned_rendered_guides(self):
        import documentation_catalog as catalog
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            source = root / 'source'; source.mkdir()
            (source / 'JSON.md').write_text('# JSON')
            (source / 'Guide.md').write_text('# Guide')
            archive = root / 'archive'
            data = archive / 'data/documentation'
            (data / 'documentation').mkdir(parents=True)
            guide = data / 'documentation/guide.json'
            ident = 'doc://org.swift-json.JSON/documentation/Documentation/Guide'
            guide.write_text(json.dumps({'kind': 'article', 'identifier': {'url': ident},
                                         'hierarchy': {'paths': [['module']]}}))
            module = data / 'json.json'
            module.write_text(json.dumps({'topicSections': [{'identifiers': [ident]}]}))
            self.assertEqual(catalog.verify_curated_articles(archive, source, 'JSON'), ['Guide'])
            module.write_text(json.dumps({'topicSections': []}))
            with self.assertRaises(ValueError):
                catalog.verify_curated_articles(archive, source, 'JSON')
            module.write_text(json.dumps({'topicSections': [{'identifiers': [ident]}]}))
            guide.unlink()
            with self.assertRaises(FileNotFoundError):
                catalog.verify_curated_articles(archive, source, 'JSON')


if __name__ == '__main__':
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    # Every test method in this file must run; a misnamed or shadowed method fails here.
    declared = len(re.findall(r'^    def test_', pathlib.Path(__file__).read_text(), re.MULTILINE))
    passed = result.wasSuccessful() and result.testsRun == declared > 0
    print('DOCUMENTATION_SITE_TESTS ' + ('passed' if passed else 'failed') + ' cases=' + str(result.testsRun))
    sys.exit(0 if passed else 1)
