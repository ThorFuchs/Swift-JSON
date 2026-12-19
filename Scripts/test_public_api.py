#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Regression tests for the public API baseline listing and check."""
import json
import pathlib
import tempfile
import unittest

import public_api

ROOT = pathlib.Path(__file__).resolve().parents[1]


def symbol(precise, path, kind='swift.func', declaration='func f()', source='Sources/JSON/Value/JSON.swift'):
    return {'kind': {'identifier': kind}, 'identifier': {'precise': precise}, 'pathComponents': path,
            'accessLevel': 'public', 'docComment': {'lines': [{'text': 'Summary.'}]},
            'declarationFragments': [{'kind': 'text', 'spelling': declaration}],
            'location': {'uri': (ROOT / source).as_uri(), 'position': {'line': 1, 'character': 0}}}


def graph(directory, name, module, symbols, relationships=()):
    (directory / name).write_text(json.dumps({'module': {'name': module}, 'symbols': symbols,
                                              'relationships': list(relationships)}))


class PublicAPITests(unittest.TestCase):
    def fixture(self, directory, extra=()):
        catalogs = {'JSONDSLCore': 'Sources/JSONDSLCore/X.swift'}
        for module in public_api.CATALOGS:
            source = catalogs.get(module, 'Sources/%s/X.swift' % module)
            graph(directory, module + '.symbols.json', module,
                  [symbol('s:' + module, [module + 'Type'], 'swift.struct', 'struct  ' + module + 'Type', source)])
        graph(directory, 'JSON@Swift.symbols.json', 'JSON',
              [symbol('s:ext', ['Int', 'jsonValue'], 'swift.property', 'var jsonValue: JSON { get }')] + list(extra),
              [{'kind': 'conformsTo', 'source': 's:ext', 'target': 's:SQ', 'targetFallback': 'Swift.Equatable'},
               {'kind': 'memberOf', 'source': 's:ext', 'target': 's:Si'}])

    def test_listing_is_sorted_normalized_and_includes_conformances(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = pathlib.Path(raw)
            self.fixture(directory)
            lines = public_api.listing(directory)
            self.assertEqual(lines, sorted(lines))
            self.assertIn('JSON\tstruct\tJSONType\tstruct JSONType', lines)
            self.assertIn('JSON\tproperty\tInt.jsonValue\tvar jsonValue: JSON { get }', lines)
            self.assertIn('JSON\tconformsTo\tInt.jsonValue\tSwift.Equatable', lines)
            self.assertFalse(any('memberOf' in line for line in lines))

    def test_check_reports_added_and_removed_declarations(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = pathlib.Path(raw)
            self.fixture(directory)
            baseline = directory / 'PublicAPI.txt'
            baseline.write_text(public_api.render(public_api.listing(directory)))
            self.assertEqual(public_api.check(directory, baseline=baseline)['status'], 'passed')
            self.fixture(directory, [symbol('s:new', ['JSON', 'added()'])])
            output = directory / 'actual.txt'
            receipt = public_api.check(directory, output, baseline=baseline)
            self.assertEqual(receipt['status'], 'failed')
            self.assertEqual(receipt['added'], ['JSON\tfunc\tJSON.added()\tfunc f()'])
            self.assertEqual(receipt['removed'], [])
            self.assertIn('JSON.added()', output.read_text())
            baseline.write_text(output.read_text().replace('JSON\tproperty\tInt.jsonValue\tvar jsonValue: JSON { get }\n', ''))
            self.fixture(directory, [symbol('s:new', ['JSON', 'added()'])])
            self.assertEqual(public_api.check(directory, baseline=baseline)['added'],
                             ['JSON\tproperty\tInt.jsonValue\tvar jsonValue: JSON { get }'])

    def test_missing_baseline_fails_with_every_declaration_added(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = pathlib.Path(raw)
            self.fixture(directory)
            receipt = public_api.check(directory, baseline=directory / 'absent.txt')
            self.assertEqual(receipt['status'], 'failed')
            self.assertEqual(len(receipt['added']), receipt['declarations'])

    def test_docs_lane_runs_the_check(self):
        source = (ROOT / 'Scripts/build_documentation.py').read_text()
        self.assertIn("public_api.check(graph_root, output / 'PublicAPI.txt')", source)


if __name__ == '__main__':
    unittest.main()
