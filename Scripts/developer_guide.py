#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""One source of truth for the task chooser, runnable guides and site routes."""
import argparse
import hashlib
import html
import json
import pathlib
import re
import sys

from documentation_catalog import PRODUCTS

ROOT = pathlib.Path(__file__).resolve().parents[1]
GUIDE = pathlib.Path('Documentation/DeveloperGuide')
EXAMPLES = pathlib.Path('Examples/DeveloperGuide')
TIERS = {
    'Everyday': 'Start with the smallest public operation and a complete example.',
    'Control': 'Choose explicit limits, reports, plans, policies and evidence when they matter.',
    'Expert': 'Keep source ownership, coverage, completion and cross-operation boundaries explicit.',
}
# This reviewed inventory is intentionally independent of the task registry. A deleted
# task must not lower the acceptance count simply by deleting its registration.
TASK_IDS = (
    'exact-read-write', 'native-codable', 'pointer-and-scalars', 'schema-plan',
    'query-occurrences', 'patch-root', 'ndjson', 'render-inspection', 'trusted-values',
    'typed-traversal', 'transform-output', 'schema-details', 'certified-example',
    'text-sequences', 'root-array-completion', 'exact-bridge', 'authored-schema',
    'inspection-batch', 'inspection-shape', 'inspection-projection', 'inspection-graph',
    'inspection-store', 'render-static', 'bounded-errors', 'generation-schema',
)
DEPENDENCIES = {
    owner: ('JSON', owner) for owner in PRODUCTS if owner != 'JSON'
}
DEPENDENCIES.update(JSON=('JSON',), JSONSchemaExamples=('JSON', 'JSONSchema', 'JSONSchemaExamples'),
                    JSONSchemaDSL=('JSON', 'JSONSchema', 'JSONSchemaDSL'))
FIELDS = {'id', 'owner', 'tier', 'title', 'description', 'boundary', 'guide', 'target', 'imports', 'products', 'marker'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def source_path(task):
    return EXAMPLES / 'Sources' / task['target'] / 'main.swift'


def catalog_path(owner):
    return pathlib.Path('Sources') / owner / 'Documentation.docc'


def load(root=ROOT):
    registry = json.loads((root / GUIDE / 'Tasks.json').read_text())
    require(set(registry) == {'schema_version', 'library_version', 'tasks'} and
            registry['schema_version'] == 1 and registry['library_version'] == '1.11.0', 'Unexpected guide schema/version')
    tasks = registry['tasks']
    require(tuple(t['id'] for t in tasks) == TASK_IDS, 'Guide task population/order differs')
    require({t['owner'] for t in tasks} == set(PRODUCTS), 'Guide does not cover every library product')
    require({t['tier'] for t in tasks} == set(TIERS), 'Missing guide tier')
    seen = set()
    for t in tasks:
        ident = t['id']
        require(set(t) == FIELDS, 'Unexpected task fields: ' + ident)
        require(t['tier'] in TIERS and t['owner'] in PRODUCTS, 'Invalid owner/tier: ' + ident)
        require(t['target'] == 'Guide' + ''.join(p.title() for p in ident.split('-')) and t['target'] not in seen,
                'Invalid or duplicate executable target: ' + ident)
        seen.add(t['target'])
        require(t['marker'] == 'DX-A ' + ident + ' PASS', 'Marker identity differs: ' + ident)
        require(tuple(t['products']) == DEPENDENCIES[t['owner']], 'Unexpected direct product selection: ' + ident)
        imports = t['imports']
        require(len(imports) == len(set(imports)) and [i for i in imports if i != 'Foundation'] == t['products'],
                'Unexpected imports: ' + ident)
        require(all(isinstance(t[k], str) and t[k].strip() and '\n' not in t[k] for k in ('title','description','boundary')),
                'Missing or multiline prose: ' + ident)
        require(bool(re.fullmatch(r'[A-Za-z0-9]+',t['guide'])) and (root / catalog_path(t['owner']) / (t['guide'] + '.md')).is_file(),
                'Missing underlying product guide: ' + ident)
        path = root / source_path(t)
        require(path.is_file() and not path.is_symlink(), 'Missing regular Swift source: ' + ident)
        source = path.read_text()
        require(re.findall(r'^import (\w+)$',source,re.M) == imports, 'Executable imports differ: ' + ident)
        require(source.endswith('\n') and '```' not in source and source.count('print("'+t['marker']+'")') == 1,
                'Invalid executable fence or marker: ' + ident)
        t['source'] = source
    source_root = root / EXAMPLES / 'Sources'
    actual = {p.relative_to(root) for p in source_root.rglob('*') if p.is_file() or p.is_symlink()}
    require(actual == {source_path(t) for t in tasks} and not any(p.is_symlink() for p in source_root.rglob('*')),
            'Unexpected guide source inventory')
    return tasks


def manifest(tasks):
    product_lines = ',\n'.join(f'        .executable(name: "{t["target"]}", targets: ["{t["target"]}"])' for t in tasks)
    target_lines = ',\n'.join(f'        .executableTarget(name: "{t["target"]}", dependencies: [' + ', '.join(
        f'.product(name: "{p}", package: "Swift-JSON")' for p in t['products']) + '])' for t in tasks)
    return ('// swift-tools-version: 6.4\n// SPDX-License-Identifier: Apache-2.0\n'
            '// Generated from Documentation/DeveloperGuide/Tasks.json.\nimport PackageDescription\n'
            'let package = Package(\n    name: "SwiftJSONDeveloperGuide",\n    platforms: [.macOS(.v15)],\n'
            '    products: [\n' + product_lines + '\n    ],\n'
            '    dependencies: [.package(name: "Swift-JSON", path: "../..")],\n'
            '    targets: [\n' + target_lines + '\n    ],\n    swiftLanguageModes: [.v6]\n)\n')


def task_block(t, include_reference):
    text = [f'### {t["title"]}', '', f'Products: {", ".join("`"+p+"`" for p in t["products"])}. '
            f'Imports: {", ".join("`"+i+"`" for i in t["imports"])}.', '', t['description'], '',
            '```swift', t['source'].rstrip('\n'), '```', '', '**Boundary.** ' + t['boundary'], '']
    if include_reference:
        p = '../../' + (catalog_path(t['owner']) / (t['guide']+'.md')).as_posix()
        text += [f'[Product guide: {t["owner"]}]({p}) · [Executable source](../../{source_path(t).as_posix()})', '']
    return '\n'.join(text)


INTRO = '''The original 24 task examples use the public Swift-JSON 1.11.0 surface and shipped with 1.12.0. Swift tools/compiler 6.4+
with Swift language mode 6 are required. Apple deployment minima are macOS 15 and
iOS/iPadOS 18; the native development SDK is 27+. Linux and WASI have separate
qualified scopes. This guide adds no public APIs or products. Documentation on
main is development documentation; use the published tag for frozen source.

Install the exact published package with `.package(url: "https://github.com/ThorFuchs/Swift-JSON.git", exact: "1.12.1")`
in your SwiftPM manifest and select only the products named by each task. For
example, choose `.product(name: "JSON", package: "Swift-JSON")` for core parsing.
Paste one complete example into a separate executable target. Each example is
standalone, including its imports and a small throwing assertion helper. Do not
combine the top-level examples into one file. The repository qualification builds
and runs these same sources against the current checkout; DX00 separately
qualified the exact 1.11.0 tag; the 1.12.0 release exact-tag consumer wave
verified the 24 tasks and 16 additional canonical consumers. Exact 1.12.1
consumer qualification is tracked separately in #142. See the [1.12.0+ location
and diagnostic guide](LocationsAndDiagnostics.md) and [complete operations](CompleteOperations.md).

Everyday, Control and Expert are reading paths, not different APIs or privileges.
Choose the smallest operation that supplies the evidence your application needs.
'''

CHOOSERS = '''## Choose the right selection operation

| Need | Use | Important distinction |
| --- | --- | --- |
| One known path | JSONPointer or scoped JSON read | Pointer text is RFC 6901, not a query; typed reads distinguish absence and null |
| Ordered traversal | JSONInspection | Typed physical/virtual scope and explicit coverage |
| Query occurrences | JSONPath | RFC 9535, ordered matches with typed locations; repeats retained |
| Transform output | JSONTransform or CLI query | Separate Transform dialect; ordered pull outputs, not JSONPath |
| Structural observations or views | JSONInspection | Reports, immutable source/owner binding and complete admission where promised |

## Choose the framing before reading

| Input | Reader | Completion |
| --- | --- | --- |
| One complete JSON value | JSONValueSequence (single document) | Complete root, trailing whitespace, EOF |
| Whitespace-separated JSON values | JSONValueSequence (whitespace-separated) | Actual separation and valid record boundaries |
| Strict physical lines | NDJSONValueSequence | LF/CRLF, or a valid final record at EOF; no recovery |
| RFC 7464 JSON text sequence | JSONTextSequence | RS-framed texts, whitespace termination for scalars; opt-in malformed syntax skip |
| Root array | JSONTopLevelArraySequence | Provisional elements, explicit document-completed event after EOF |
| Root array with byte spans | JSONLocatedTopLevelArraySequence | Same completion, half-open UTF-8 byte spans; caller retains source |
| Syntax events | JSONEventSequence | Provisional syntax, completion according to framing |

Use a local iterator in an async function, never concurrent mutating pulls on one
iterator. Await sink acceptance with JSONAsyncWriter or JSONTextSequenceWriter;
bytes already accepted cannot be recalled. Stage data when whole-document
publication must be atomic, using caller-owned capacity and persistence policy.

## Choose how much evidence to retain

Plain values are convenient; choose an operation report when accounting is part of
the decision. Keep report-first coverage, certification and completion results
when they are intrinsic to the operation. Separate public calls have independent
budgets. Logical retention is not heap size, RSS, caller instructions or latency.
The 49 core finite capacity/work policies remain in force. Do not treat cancellation,
exhaustion or a missing completion event as an empty successful result.

An invalid schema verdict is data; malformed schema, failure to resolve an explicit
resource, resource exhaustion or cancellation are operational errors. JSONDiagnostic
recognizes JSONFailure, the cause of JSONAccessFailure and CancellationError;
other errors become callerError without arbitrary descriptions. Catch product-specific
errors (for example JSONPathCompilationFailure, JSONTransformFailure, JSONStoreFailure or
JSONHTMLFailure) through their owning API, not through an assumed universal adapter.
Do not confuse typed Transform cancellation with a core CancellationError.

## Choose your rendering and structural evidence

JSONInspection distinguishes observed rows, complete source snapshots, checked
projections, directed graphs and configured stores. A shape observation is not a
schema or matrix proof. An ordinal or store position belongs to its captured source
or store. Replacing a root drops stale byte spans; rebuild views and obtain new
positions. Use the owning guides for set/matrix and sparse-table admission.

JSONRendering defaults to interactive structured inspection. Choose formatted explicitly
for script-free output, and choose complete output, link/preview and print policy
according to your intent. Difference rendering is not a new patch algorithm.
Native prepared transfer/PDF backends have their own Apple availability and
qualification. Browser behavior and receiver UI are not implied by rendering reports.
'''


def central(tasks):
    head = ['# Developer guide', '', '<!-- Generated by Scripts/developer_guide.py; edit the registry and executable sources. -->', '', INTRO.rstrip(), '',
            '## Task chooser', '', '| Level | Task | Products |', '| --- | --- | --- |']
    for tier in TIERS:
        for t in tasks:
            if t['tier'] != tier: continue
            p = '../../' + (catalog_path(t['owner']) / 'DeveloperTasks.md').as_posix()
            head.append(f'| {tier} | [{t["title"]}]({p}) | {", ".join(t["products"])} |')
    head += ['', CHOOSERS.rstrip(), '', '## Runnable examples', '']
    for tier, intro in TIERS.items():
        head += [f'## {tier}', '', intro, '']
        head += [task_block(t, True) for t in tasks if t['tier'] == tier]
    return '\n'.join(head).rstrip()+'\n'


def article(owner,tasks):
    out = [f'# Developer tasks for {owner}', '', 'Runnable public examples using the shipped 1.11.0 surface.', '',
           'Choose the smallest operation first; each example is a complete executable,',
           'not a fragment requiring a hidden fixture or an internal import. Explicit limits,',
           'failure, coverage and ownership boundaries remain part of the owning contract.', '']
    for tier,intro in TIERS.items():
        selected = [t for t in tasks if t['owner']==owner and t['tier']==tier]
        if selected:
            out += [f'## {tier}', '', intro, '']
            out += [task_block(t,False) for t in selected]
    return '\n'.join(out).rstrip()+'\n'


def generated(tasks):
    result = {GUIDE / 'README.md': central(tasks), EXAMPLES / 'Package.swift': manifest(tasks)}
    result.update({catalog_path(owner) / 'DeveloperTasks.md': article(owner,tasks) for owner in PRODUCTS})
    return result


def check(root=ROOT,write=False):
    tasks=load(root)
    for path,text in generated(tasks).items():
        if write:
            (root/path).write_text(text)
        else:
            require((root/path).read_bytes() == text.encode(), 'Generated guide or manifest differs: '+str(path))
    for owner in PRODUCTS:
        require((root/catalog_path(owner)/(owner+'.md')).read_text().count('<doc:DeveloperTasks>')==1,
                'Task guide not curated exactly once: '+owner)
    return tasks


def site_html(base_path,tasks,source_url):
    """Render only our own reviewed text and literal code; never embed arbitrary HTML."""
    def esc(s): return html.escape(s,quote=True)
    nav=' '.join(f'<a href="#{tier.lower()}">{tier}</a>' for tier in TIERS)
    sections=[]
    chooser=[]
    for tier,intro in TIERS.items():
        choices=''.join(f'<li><a href="#{esc(t["id"])}">{esc(t["title"])}</a></li>' for t in tasks if t['tier']==tier)
        chooser.append(f'<section><h3>{tier}</h3><ul>{choices}</ul></section>')
        articles=[]
        for t in tasks:
            if t['tier'] != tier: continue
            route=f'{base_path}/{t["owner"]}/documentation/documentation/{t["guide"].lower()}/'
            tasks_route=f'{base_path}/{t["owner"]}/documentation/documentation/developertasks/'
            articles.append(f'<article id="{esc(t["id"])}"><h3>{esc(t["title"])}</h3>'
                            f'<p class="products">Products: {esc(", ".join(t["products"]))}</p>'
                            f'<p>{esc(t["description"])}</p><details><summary>Complete Swift example</summary>'
                            f'<pre><code>{esc(t["source"])}</code></pre></details><p><strong>Boundary.</strong> {esc(t["boundary"])}</p>'
                            f'<p><a href="{esc(tasks_route)}">Runnable product guide</a> · <a href="{esc(route)}">Detailed contract</a></p></article>')
        sections.append(f'<section id="{tier.lower()}"><h2>{tier}</h2><p>{esc(intro)}</p>'+''.join(articles)+'</section>')
    # Full prose/choosers are on the generated source guide; online cards use identical registry and source bytes.
    return f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Developer guide · Swift-JSON</title><style>
:root {{color-scheme:light dark; font:16px/1.6 system-ui,sans-serif}} body {{max-width:70rem;margin:auto;padding:1.5rem}} a {{text-underline-offset:.18em}} a:focus-visible,summary:focus-visible {{outline:3px solid currentColor;outline-offset:3px}} nav {{display:flex;gap:1.2rem;flex-wrap:wrap}} article {{border-top:1px solid #8886;padding:1rem 0}} .products {{font-size:.92rem}} pre {{overflow:auto;padding:1rem;border:1px solid #8886;border-radius:.5rem}} summary {{cursor:pointer;font-weight:600}} section {{margin-top:2rem}} h1 {{font-size:clamp(2rem,4vw,3rem);line-height:1.1}} h3 {{margin-bottom:.4rem}}
</style></head><body><header><nav aria-label="Guide navigation"><a href="{esc(base_path)}/">All product references</a>{nav}</nav></header>
<main><h1>Developer guide</h1><p>Start with a task. Learn the public API through the original 1.11.0-surface tasks released in 1.12.0 through standalone examples, explicit products and clear operation boundaries. This site tracks development source; the released library is independently versioned.</p>
<p>Swift 6.4+ · macOS 15 / iOS 18 deployment · select only the products named by each task. For a published dependency, pin <code>1.12.1</code> from the Swift-JSON repository. Each code sample is a complete executable.</p>
<p><a href="{esc(source_url)}">Full installation instructions, framing and selection choosers</a></p>
<h2>Choose a task</h2><nav aria-label="Task chooser">{''.join(chooser)}</nav>{''.join(sections)}</main></body></html>'''


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true',help='Regenerate explicitly; CI checks without writing')
    args=parser.parse_args()
    tasks=check(write=args.write)
    print(json.dumps({'status':'PASS_SOURCE_BINDINGS','tasks':len(tasks),'library_products':len({t['owner'] for t in tasks}),
                      'docc_articles':len(PRODUCTS),'source_files':len(tasks),
                      'tiers':{tier:sum(t['tier']==tier for t in tasks) for tier in TIERS}},indent=2))


if __name__=='__main__':
    main()
