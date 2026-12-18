#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Prepare and verify a static GitHub Pages site from the qualified native DocC archives."""
import hashlib
import html
from html.parser import HTMLParser
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import urllib.parse

from documentation_catalog import PRODUCTS, CATALOGS
from developer_guide import check as check_developer_guide, site_html
from documentation_release import REPOSITORY, load_metadata
from preflight import collect

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE_PATH = '/Swift-JSON'
SITE_URL = 'https://thorfuchs.github.io' + BASE_PATH + '/'
GUIDES = {'JSON': ('Exact values and native coding', 'exactvaluesandcoding'),
          'JSONSchema': ('Offline schema validation', 'offlinevalidation'),
          'JSONSchemaExamples': ('Verified exact candidates', 'verifiedcandidates'),
          'JSONStreaming': ('Completion and backpressure', 'completionandbackpressure'),
          'JSONPatch': ('Choosing and applying patches', 'applyingpatches'),
          'JSONRendering': ('Exact interactive HTML', 'interactiverendering'),
          'JSONBridges': ('Opt-in native conversions', 'numericfidelity'),
          'JSONInspection': ('Exact bounded structural traversal', 'traversal'),
          'JSONPath': ('Bounded RFC 9535 queries', 'boundedqueries'),
          'JSONInspection': ('Choose structural tasks', 'developertasks'),
          'JSONTransform': ('Scoped exact transformations', 'scopedtransforms'),
          'JSONValueDSL': ('Trusted exact value authoring', 'authoredvalues'),
          'JSONSchemaDSL': ('Authored schemas, engine validation', 'authoredschemas'),
          'JSONFoundationModels': ('Exact values for guided generation', 'guidedgeneration')}
DESCRIPTIONS = {
    'JSON': 'Exact values, strict UTF-8, native Codable, Pointer, presence and finite resource reports.',
    'JSONSchema': 'Draft 2020-12, explicit offline registries, immutable plans, annotations and bounded regex.',
    'JSONSchemaExamples': 'Opt-in deterministic exact candidates and conservative typed proposals, with native offline certification and finite budgets.',
    'JSONStreaming': 'Pull events and values, strict NDJSON, RFC 7464, root-array completion and awaited output chunks.',
    'JSONPatch': 'Transactional RFC 6902 JSON Patch and RFC 7396 Merge Patch with exact value semantics.',
    'JSONRendering': 'Exact standalone HTML with offline disclosure/search and native-byte copy/download.',
    'JSONBridges': 'Opt-in trusted integer construction and policy-explicit Double and Foundation Decimal projection.',
    'JSONInspection': 'Exact typed DFS with physical and virtual scopes, explicit coverage and one cumulative budget.',
    'JSONPath': 'Immutable RFC 9535 queries, ordered occurrences, exact paths, typed filters and finite budgets.',
    'JSONInspection': 'Observed rows, complete source snapshots, checked projections, directed graphs, batches and configured read-only stores.',
    'JSONTransform': 'Exact query plans and guarded pull executions with cumulative finite limits.',
    'JSONValueDSL': 'Trusted authored exact objects and arrays with finite finalization.',
    'JSONSchemaDSL': 'Trusted authored schema declarations using native compilation and evaluation.',
    'JSONFoundationModels': 'Exact JSON values and JSON Schema for Foundation Models generated content and generation schemas.'}


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.urls = []

    def handle_starttag(self, tag, attrs):
        for key, value in attrs:
            if key in ('href', 'src') and value:
                self.urls.append(value)


def source_commit():
    top = subprocess.run(['git', 'rev-parse', '--show-toplevel'], cwd=ROOT, capture_output=True, text=True)
    if top.returncode or pathlib.Path(top.stdout.strip()).resolve() != ROOT:
        return None
    dirty = subprocess.run(['git', 'status', '--porcelain'], cwd=ROOT, capture_output=True, text=True, check=True)
    # Scripts/ci.py regenerates the CLI source identity between releases (it is
    # derived from the committed sources), so that one file may differ.
    changed = [line for line in dirty.stdout.splitlines()
               if line.strip() and not line.endswith('Sources/JSONCLIEngine/CLIBuildIdentity.swift')]
    if changed:
        if os.environ.get('GITHUB_ACTIONS') == 'true':
            raise ValueError('Publication inputs differ from the checked-out commit')
        return None
    return subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()


def source_version():
    """Read the source line's existing version authority, never the latest release."""
    source = (ROOT / 'Sources/JSONCLIEngine/CLIReleaseVersion.swift').read_text()
    versions = re.findall(r'^\s*package static let value = "([^"]+)"\s*$', source, re.MULTILINE)
    if len(versions) != 1:
        raise ValueError('Missing or ambiguous CLI source version')
    return versions[0]


def observed_release():
    path = os.environ.get('SWIFT_JSON_RELEASE_METADATA')
    if path:
        return load_metadata(path)
    if os.environ.get('GITHUB_ACTIONS') == 'true':
        raise ValueError('CI documentation requires an observed latest-release snapshot')
    return None


def landing(commit, release=None):
    cards = []
    for product in PRODUCTS:
        route = BASE_PATH + '/' + product + '/documentation/' + product.lower() + '/'
        title, guide = GUIDES[product]
        guide_route = BASE_PATH + '/' + product + '/documentation/documentation/' + guide + '/'
        cards.append(f'''<article class="card">
<h2><a href="{route}">{product}</a></h2><p>{DESCRIPTIONS[product]}</p>
<a class="reference" href="{route}">API reference <span aria-hidden="true">→</span></a>
<a href="{guide_route}">{title}</a></article>''')
    source = (f'<a href="{REPOSITORY}/commit/{commit}"><code>{commit[:12]}</code></a>'
              if commit else 'Local preview')
    if release:
        stable = (f'Latest stable: <a href="{html.escape(release["release_url"], quote=True)}">'
                  f'Swift-JSON {html.escape(release["version"])}</a>. For a frozen reference, use its ')
        if release['documentation_url']:
            stable += f'<a href="{html.escape(release["documentation_url"], quote=True)}">compiled DocC catalogs</a> or '
        stable += f'<a href="{html.escape(release["source_url"], quote=True)}">tagged source documentation</a>.'
    else:
        stable = (f'<a href="{REPOSITORY}/releases/latest">Latest stable release and versioned documentation</a>. '
                  'This local preview has no observed release metadata.')
    return f'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Swift-JSON Documentation</title>
<meta name="description" content="Exact JSON for modern Swift. Explore the JSON, JSONSchema, JSONStreaming, JSONPatch and JSONRendering API references and guides.">
<link rel="canonical" href="{SITE_URL}">
<style>
:root {{ color-scheme: light dark; --background: #f7f9fc; --surface: #fff; --text: #182335; --muted: #4e5d73; --link: #135dc7; --border: #dce3ed; }}
* {{ box-sizing: border-box; }} body {{ margin: 0; background: var(--background); color: var(--text); font: 17px/1.65 system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }}
a {{ color: var(--link); text-underline-offset: .18em; }} a:hover {{ text-decoration-thickness: 2px; }} a:focus-visible {{ outline: 3px solid var(--link); outline-offset: 5px; border-radius: 2px; }}
.skip {{ position: absolute; top: -100px; left: 1rem; padding: .6rem 1rem; background: var(--surface); }} .skip:focus {{ top: 1rem; }}
.container {{ max-width: 1080px; margin: 0 auto; padding: 0 28px; }}
header {{ border-bottom: 1px solid var(--border); background: var(--surface); }} nav {{ display: flex; align-items: center; justify-content: space-between; gap: 24px; min-height: 76px; }}
.brand {{ font-weight: 700; color: var(--text); text-decoration: none; letter-spacing: -.025em; }} .nav-links {{ display: flex; flex-wrap: wrap; gap: 24px; font-size: 15px; }}
main {{ padding-top: 58px; }} .eyebrow {{ font-size: 13px; font-weight: 650; text-transform: uppercase; letter-spacing: .1em; color: var(--muted); }}
h1 {{ font-size: clamp(36px, 6vw, 54px); line-height: 1.12; letter-spacing: -.045em; margin: 16px 0 22px; }}
.intro {{ max-width: 790px; font-size: 21px; line-height: 1.6; color: var(--muted); }} .baseline {{ margin: 22px 0 36px; font-size: 15px; color: var(--muted); }}
.grid {{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 20px; }}
.card {{ display: flex; flex-direction: column; align-items: flex-start; padding: 28px; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }}
.card h2 {{ font-size: 25px; margin: 0; letter-spacing: -.025em; }} .card h2 a {{ color: var(--text); text-decoration: none; }} .card p {{ color: var(--muted); margin: 14px 0 22px; flex: 1; }} .card > a {{ font-size: 15px; }} .reference {{ font-weight: 650; margin-bottom: 12px; }}
.details {{ margin: 42px 0 48px; max-width: 840px; }} .details h2 {{ font-size: 22px; margin-bottom: 12px; }} .details p {{ color: var(--muted); }}
footer {{ border-top: 1px solid var(--border); padding: 24px 0 36px; color: var(--muted); font-size: 14px; }} code {{ font-size: .95em; }}
@media (prefers-color-scheme: dark) {{ :root {{ --background: #111823; --surface: #192332; --text: #e8edf5; --muted: #b2bfd1; --link: #88b9ff; --border: #33435a; }} }}
@media (max-width: 650px) {{ .container {{ padding: 0 20px; }} nav {{ align-items: flex-start; flex-direction: column; gap: 8px; padding-top: 16px; padding-bottom: 16px; }} main {{ padding-top: 38px; }} .grid {{ grid-template-columns: 1fr; }} .card {{ padding: 24px; }} .intro {{ font-size: 19px; }} }}
</style></head><body>
<a class="skip" href="#content">Skip to documentation</a>
<header><nav class="container" aria-label="Main navigation"><a class="brand" href="{BASE_PATH}/">Swift-JSON</a>
<div class="nav-links"><a href="{BASE_PATH}/developer/">Developer guide</a><a href="{REPOSITORY}#installation">Get started</a><a href="{REPOSITORY}">GitHub</a><a href="{REPOSITORY}/issues">Support</a></div></nav></header>
<main id="content" class="container"><div class="eyebrow">Swift-JSON documentation</div>
<h1>Exact JSON. Clear contracts.</h1>
<p class="intro">Keep decimal values exact, Unicode scalar keys distinct and resource use explicit. Explore {len(PRODUCTS)} Swift libraries that carry those semantics from input bytes to validated, transformed and encoded output.</p>
<p class="baseline">Swift 6.4+ · Swift language mode 6 · macOS/SDK 27+ · No package dependencies</p>
<p class="baseline">{stable}</p>
<section class="details"><h2>Start with a task</h2><p><a href="{BASE_PATH}/developer/">Developer guide: Everyday, Control and Expert</a> — complete examples, explicit products and operation boundaries.</p></section>
<section class="grid" aria-label="Product references">{''.join(cards)}</section>
<section class="details"><h2>Start with the contract</h2>
<p>Read the <a href="{REPOSITORY}#readme">package overview and executable examples</a>, then choose a reference above. The <a href="{REPOSITORY}/blob/main/Documentation/README.md">behavior contracts</a> explain exact numbers, scalar identity, offline schema evaluation, cumulative budgets and stream completion.</p>
<p>These native DocC references track <code>main</code> and publish after native, safety and documentation CI pass. Retain your resolved package commit for reproducible dependencies. Build source: {source}. <a href="{BASE_PATH}/build-info.json">Build information</a>.</p></section></main>
<footer><div class="container">Maintained by <a href="https://github.com/ThorFuchs">Thorsten Fuchs</a> · <a href="{REPOSITORY}/blob/main/LICENSE">Apache-2.0</a> · <a href="{REPOSITORY}/blob/main/THIRD_PARTY_NOTICES.md">Upstream notices</a> · <a href="{REPOSITORY}/security/advisories/new">Private vulnerability reporting</a></div></footer>
</body></html>'''


def verify_site(site):
    paths = sorted(site.rglob('*'))
    if any(p.is_symlink() for p in paths):
        raise ValueError('Site contains a symlink')
    count = 0
    for path in paths:
        if not path.is_file():
            continue
        if path.suffix in ('.html', '.json', '.js', '.css', '.txt', '.xml'):
            text = path.read_text()
            if re.search(r'/Users/' + r'thorfuchs/|github_pat_[A-Za-z0-9_]{30,}|gh[pousr]_[A-Za-z0-9]{30,}|-----BEGIN .*PRIVATE KEY-----', text):
                raise ValueError('Private path or credential marker in site: ' + str(path.relative_to(site)))
        if path.suffix != '.html':
            continue
        links = Links()
        links.feed(path.read_text())
        for raw in links.urls:
            url = urllib.parse.urlsplit(raw)
            if url.scheme or url.netloc or not url.path:
                continue
            target = urllib.parse.unquote(url.path)
            if target.startswith('/'):
                if not target.startswith(BASE_PATH + '/'):
                    raise ValueError('Link outside project base path in ' + str(path.relative_to(site)) + ': ' + raw)
                target_path = site / target[len(BASE_PATH) + 1:]
            else:
                target_path = path.parent / target
            target_path = target_path.resolve()
            if site.resolve() not in target_path.parents and target_path != site.resolve():
                raise ValueError('Link escapes site: ' + raw)
            if not target_path.is_file() and not (target_path / 'index.html').is_file():
                raise ValueError('Missing local route or asset: ' + raw)
            count += 1
    return count


def navigation_index(product_root, product):
    """Require the native Swift index for this catalog, including its guide routes."""
    path = product_root / 'index/index.json'
    if path.is_symlink():
        raise ValueError('Symlink navigation index: ' + product)
    data = path.read_bytes()
    index = json.loads(data)
    if not isinstance(index, dict) or index.get('includedArchiveIdentifiers') != ['org.swift-json.' + product]:
        raise ValueError('Navigation index catalog differs: ' + product)
    languages = index.get('interfaceLanguages')
    roots = languages.get('swift') if isinstance(languages, dict) else None
    if (not isinstance(roots, list) or len(roots) != 1 or not isinstance(roots[0], dict)
        or roots[0].get('path') != '/documentation/' + product.lower()
        or roots[0].get('type') != 'module'):
        raise ValueError('Missing native Swift navigation root: ' + product)
    pending, routes = list(roots), set()
    while pending:
        node = pending.pop()
        if not isinstance(node, dict) or not isinstance(node.get('children', []), list):
            raise ValueError('Invalid native navigation node: ' + product)
        pending.extend(node.get('children', []))
        route = node.get('path')
        if route is None:
            continue
        if not isinstance(route, str) or not route.startswith('/documentation/'):
            raise ValueError('Invalid native navigation route: ' + product)
        target = (product_root / route.lstrip('/') / 'index.html').resolve()
        if product_root.resolve() not in target.parents or not target.is_file():
            raise ValueError('Missing or escaping navigation route: ' + product + route)
        routes.add(route)
    guides = sorted('/' + p.parent.relative_to(product_root).as_posix()
                    for p in (product_root / 'documentation/documentation').rglob('index.html'))
    if not guides or any(route not in routes for route in guides):
        raise ValueError('Missing authored guides in navigation index: ' + product)
    return data, guides


def install_guide_navigation_index(product_root, product):
    # The native client treats the guide namespace "documentation" as a locale
    # when resolving its index. Preserve every emitted route and the native JSON;
    # supply the same bytes at the additional URL requested on guide pages.
    data, _ = navigation_index(product_root, product)
    destination = product_root / 'index/documentation/index.json'
    if destination.parent.is_symlink() or destination.is_symlink():
        raise ValueError('Symlink guide navigation index: ' + product)
    destination.parent.mkdir(exist_ok=True)
    destination.write_bytes(data)


def verify_navigation_indexes(site):
    records = []
    for product in PRODUCTS:
        data, guides = navigation_index(site / product, product)
        alias = site / product / 'index/documentation/index.json'
        if alias.is_symlink() or alias.read_bytes() != data:
            raise ValueError('Guide navigation index differs from native bytes: ' + product)
        records.append({'product': product, 'native_index': product + '/index/index.json',
                        'guide_index': alias.relative_to(site).as_posix(),
                        'sha256': hashlib.sha256(data).hexdigest(), 'guides': guides})
    return records


def main():
    output = ROOT / '.build/handoff/pages'
    output.mkdir(parents=True, exist_ok=True)
    site = output / 'site'
    receipt = {'schema_version': 1, 'status': 'failed', 'site_url': SITE_URL,
               'environment': collect(), 'transforms': []}
    try:
        if receipt['environment']['status'] != 'passed':
            raise ValueError('Supported native toolchain unavailable')
        release = observed_release()
        receipt['latest_release'] = release
        catalogs = ROOT / '.build/handoff/docc'
        # Verify the exact compiler outputs already packaged by the DocC lane.
        manifest = catalogs / 'compiled-catalogs.MANIFEST.sha256'
        inputs = []
        for line in manifest.read_text().splitlines():
            expected, name = line.split('  ', 1)
            path = catalogs / name
            if path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
                raise ValueError('Qualified DocC file differs: ' + name)
            inputs.append({'path': name, 'sha256': expected})
        if not inputs:
            raise ValueError('Zero qualified DocC inputs')
        receipt['catalog_input_files'] = len(inputs)
        receipt['catalog_manifest_sha256'] = hashlib.sha256(manifest.read_bytes()).hexdigest()
        if site.exists():
            shutil.rmtree(site)
        site.mkdir()
        for product in CATALOGS:
            command = ['xcrun', 'docc', 'process-archive', 'transform-for-static-hosting',
                       str(catalogs / (product + '.doccarchive')), '--output-path', str(site / product),
                       '--hosting-base-path', BASE_PATH + '/' + product]
            log = output / (product + '.log')
            with log.open('w') as stream:
                result = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT, timeout=180)
            entry = {'product': product, 'command': [arg.replace(str(ROOT), '.') for arg in command],
                     'exit_code': result.returncode, 'log': log.relative_to(ROOT).as_posix(),
                     'log_sha256': hashlib.sha256(log.read_bytes()).hexdigest()}
            receipt['transforms'].append(entry)
            if result.returncode:
                raise ValueError('Native static-hosting transformation failed: ' + product)
            routes = [product.lower()]
            if product in PRODUCTS:
                install_guide_navigation_index(site / product, product)
                routes.append('documentation/' + GUIDES[product][1])
            for route in routes:
                if not (site / product / 'documentation' / route / 'index.html').is_file():
                    raise ValueError('Missing product root or guide: ' + route)
            if product == 'JSONSchemaExamples':
                guides = ['verifiedcandidates', 'typedconstruction', 'advancedconstruction',
                          'deterministicconstruction', 'policiesandlimits']
                for guide in guides:
                    if not (site / product / 'documentation/documentation' / guide / 'index.html').is_file():
                        raise ValueError('Missing schema-examples guide: ' + guide)
                receipt['schema_example_guides_verified'] = guides
            # DocC transforms its emitted routes but retains the original archive
            # root template. Make the product entry point an explicit static redirect.
            route = BASE_PATH + '/' + product + '/documentation/' + product.lower() + '/'
            (site / product / 'index.html').write_text(f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="refresh" content="0; url={route}"><link rel="canonical" href="https://thorfuchs.github.io{route}"><title>{product} · Swift-JSON</title><p><a href="{route}">Open the {product} reference</a>.</p></html>')
        commit = source_commit()
        receipt['source_commit'] = commit
        (site / 'index.html').write_text(landing(commit, release))
        tasks = check_developer_guide()
        developer = site / 'developer'
        developer.mkdir()
        (developer / 'index.html').write_text(site_html(BASE_PATH, tasks, REPOSITORY + '/blob/' + (commit or 'main') + '/Documentation/DeveloperGuide/README.md'))
        receipt['developer_guide_tasks'] = len(tasks)
        receipt['developer_guide_sha256'] = hashlib.sha256((developer / 'index.html').read_bytes()).hexdigest()
        (site / '.nojekyll').touch()
        (site / '404.html').write_text(f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Page not found · Swift-JSON</title><h1>Page not found</h1><p><a href="{BASE_PATH}/">Open Swift-JSON documentation</a> or <a href="{REPOSITORY}">browse the source</a>.</p></html>')
        (site / 'build-info.json').write_text(json.dumps({
            'repository': REPOSITORY, 'source_commit': commit,
            'ci_run': REPOSITORY + '/actions/runs/' + os.environ['GITHUB_RUN_ID'] if os.environ.get('GITHUB_RUN_ID') else None,
            'swift': receipt['environment']['swift'], 'sdk': receipt['environment']['sdk'],
            'macos': receipt['environment']['macos'], 'swift_language_mode': '6',
            'products': list(PRODUCTS), 'catalogs': list(CATALOGS), 'channel': 'development',
            'source_version': source_version(),
            'latest_stable_observed': release['tag'] if release else None,
            'stable_release': release['release_url'] if release else None,
            'latest_release': release}, indent=2) + '\n')
        routes = sorted(p.relative_to(site).parent.as_posix() + '/' for p in site.rglob('index.html'))
        urls = [SITE_URL if route == './' else SITE_URL + urllib.parse.quote(route, safe='/') for route in routes]
        (site / 'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + ''.join('<url><loc>' + html.escape(url) + '</loc></url>\n' for url in urls) + '</urlset>\n')
        (site / 'robots.txt').write_text('User-agent: *\nAllow: /\nSitemap: ' + SITE_URL + 'sitemap.xml\n')
        receipt['navigator_indexes'] = verify_navigation_indexes(site)
        receipt['local_links_verified'] = verify_site(site)
        receipt['static_routes'] = len(routes)
        paths = sorted(p for p in site.rglob('*') if p.is_file())
        manifest = output / 'site.MANIFEST.sha256'
        manifest.write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest() + '  ' + p.relative_to(site).as_posix() + '\n' for p in paths))
        receipt['site_files'] = len(paths)
        receipt['site_manifest'] = manifest.relative_to(ROOT).as_posix()
        receipt['site_manifest_sha256'] = hashlib.sha256(manifest.read_bytes()).hexdigest()
        receipt['status'] = 'passed'
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        receipt['error'] = str(error)
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
