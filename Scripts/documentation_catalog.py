#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Verify compiler-derived public Swift comments and executable README examples."""
import json
import pathlib
import re
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[1]
PRODUCTS = ('JSON', 'JSONSchema', 'JSONSchemaExamples', 'JSONStreaming', 'JSONPatch', 'JSONRendering', 'JSONBridges', 'JSONPath', 'JSONInspection', 'JSONTransform', 'JSONValueDSL', 'JSONSchemaDSL', 'JSONFoundationModels', 'JSONCommands', 'JSONCodeGen', 'JSONCBOR')

SUPPORT_MODULES = ('JSONDSLCore',)
CATALOGS = PRODUCTS + SUPPORT_MODULES

def public_symbols(graph_dir):
    """Return unique authored declarations, excluding extension containers/synthesis."""
    symbols = {}
    for graph in sorted(graph_dir.glob('*.json')):
        data = json.loads(graph.read_text())
        module = data['module']['name']
        if module not in CATALOGS:
            continue
        for symbol in data['symbols']:
            location = symbol.get('location')
            if not location or symbol['kind']['identifier'] == 'swift.extension':
                continue
            source = pathlib.Path(urllib.parse.unquote(urllib.parse.urlparse(location['uri']).path))
            try:
                relative = source.resolve().relative_to(ROOT)
            except ValueError:
                raise ValueError('Symbol location outside checkout: ' + symbol['names']['title'])
            if relative.parts[:2] != ('Sources', module):
                raise ValueError('Unexpected public symbol owner: ' + str(relative))
            if symbol['accessLevel'] != 'public':
                raise ValueError('Non-public symbol in public graph')
            identifier = symbol['identifier']['precise']
            symbols[identifier] = dict(symbol, module=module, source=relative.as_posix())
    for module in CATALOGS:
        if not any(s['module'] == module for s in symbols.values()):
            raise ValueError('No authored symbols for ' + module)
    return sorted(symbols.values(), key=lambda s: (s['module'], s['pathComponents'], s['identifier']['precise']))


def comment_text(symbol):
    return '\n'.join(line['text'] for line in symbol.get('docComment', {}).get('lines', []))


def verify_comments(symbols):
    failures = []
    for symbol in symbols:
        text = comment_text(symbol)
        label = symbol['module'] + '.' + '.'.join(symbol['pathComponents'])
        if not text.strip() or text.lstrip().startswith('- '):
            failures.append(label + ': missing summary')
        for parameter in symbol.get('functionSignature', {}).get('parameters', []):
            name = parameter.get('internalName', parameter['name'])
            if not re.search(r'^\s*- (?:Parameter )?' + re.escape(name) + r':\s*\S', text, re.M):
                failures.append(label + ': missing parameter ' + name)
    return {'authored_public_symbols': len(symbols),
            'documented_public_symbols': sum(bool(comment_text(s).strip()) for s in symbols),
            'products': {m: sum(s['module'] == m for s in symbols) for m in CATALOGS},
            'policy': 'All authored public declarations and named parameters; compiler-synthesized declarations and extension containers excluded.',
            'errors': failures}


RELEASE_GUIDE_EXAMPLES = {
    'Sources/JSONPath/Documentation.docc/BoundedQueries.md': 'let queryRoot =',
    'Sources/JSONSchema/Documentation.docc/JSONSchema.md': 'let diagnosticSchema =',
    'Sources/JSON/Documentation.docc/ExactValuesAndCoding.md': 'var integerWriting =',
}


def verify_release_guide_examples(blocks):
    """Require one byte-identical README/DocC fence per 1.11 entry point."""
    for path, marker in RELEASE_GUIDE_EXAMPLES.items():
        expected = [block for block in blocks if marker in block]
        actual = [block for block in re.findall(r'```swift\n(.*?)\n```',
                  (ROOT / path).read_text(), re.S) if marker in block]
        if len(expected) != 1 or actual != expected:
            raise ValueError('Missing, duplicate or drifting release guide example: ' + path)


def verify_curated_articles(archive, catalog, module):
    """Check every authored guide exists and is directly reachable from its module."""
    data = archive / 'data/documentation'
    root = json.loads((data / (module.lower() + '.json')).read_text())
    curated = {ident for group in root.get('topicSections', []) for ident in group['identifiers']}
    articles = []
    for source in sorted(catalog.glob('*.md')):
        if source.stem == module:
            continue
        article = json.loads((data / 'documentation' / (source.stem.lower() + '.json')).read_text())
        identifier = article['identifier']['url']
        if (article.get('kind') != 'article' or identifier not in curated
                or not article.get('hierarchy', {}).get('paths')):
            raise ValueError('Uncurated compiled guide: ' + module + '/' + source.stem)
        articles.append(source.stem)
    return articles


def readme_examples():
    """Return the standalone consumer source used to execute README Swift fences."""
    blocks = re.findall(r'```swift\n(.*?)\n```', (ROOT / 'README.md').read_text(), re.S)
    if len(blocks) < 3 or not blocks[0].startswith('.package(') or not blocks[1].startswith('.product('):
        raise ValueError('Expected installation manifest fragments followed by executable Swift examples')
    verify_release_guide_examples(blocks)
    imports, declarations, body = [], [], []
    for block in blocks[2:]:
        lines = block.splitlines()
        imports += [line for line in lines if line.startswith('import ')]
        block = '\n'.join(line for line in lines if not line.startswith('import ')).strip()
        if block.startswith('func inspectArray'):
            declarations.append(block)
        else:
            body.append(block)
    source = '// SPDX-License-Identifier: Apache-2.0\n// Compiled README examples; checked by the documentation lane.\n'
    source += '\n'.join(dict.fromkeys(imports)) + '\n\n'
    source += '\n\n'.join(declarations) + '\n\nfunc runREADMEExamples() throws {\n'
    source += '\n\n'.join('\n'.join(('    ' + line if line else '') for line in b.splitlines()) for b in body) + '\n}\n'
    return source, len(blocks) - 2
