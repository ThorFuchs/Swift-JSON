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

import documentation_gallery
import documentation_pages
from documentation_catalog import PRODUCTS, CATALOGS
from documentation_pages import BASE_PATH, SITE_URL
from developer_guide import check as check_developer_guide
from documentation_release import REPOSITORY, load_metadata
from preflight import collect

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROUTES = ROOT / 'Documentation/Site/routes.txt'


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
    return documentation_gallery.source_version(ROOT)


def observed_release():
    path = os.environ.get('SWIFT_JSON_RELEASE_METADATA')
    if path:
        return load_metadata(path)
    if os.environ.get('GITHUB_ACTIONS') == 'true':
        raise ValueError('CI documentation requires an observed latest-release snapshot')
    return None


def developer_kit(source):
    """The kit version in a source tree and the library version it was validated with."""
    plugin = json.loads((source / 'plugins/swift-json/plugin.json').read_text())
    references = source / 'plugins/swift-json/skills/swift-json/references'
    compatibility = json.loads((references / 'compatibility.json').read_text())
    return {'kit_version': plugin['version'], 'kit_library': compatibility['validated_library']['version']}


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


def guide_titles(product_root, product):
    """Each authored guide's address and title, in the order of DocC's own navigation."""
    data, _ = navigation_index(product_root, product)
    prefix, found = '/documentation/documentation/', {}

    def visit(nodes):
        for node in nodes:
            path = node.get('path') or ''
            if path.startswith(prefix):
                found.setdefault(path[len(prefix):], node['title'])
            visit(node.get('children', []))
    visit(json.loads(data)['interfaceLanguages']['swift'])
    return list(found.items())


def verify_navigation_indexes(site, products=PRODUCTS):
    records = []
    for product in products:
        data, guides = navigation_index(site / product, product)
        alias = site / product / 'index/documentation/index.json'
        if alias.is_symlink() or alias.read_bytes() != data:
            raise ValueError('Guide navigation index differs from native bytes: ' + product)
        records.append({'product': product, 'native_index': product + '/index/index.json',
                        'guide_index': alias.relative_to(site).as_posix(),
                        'sha256': hashlib.sha256(data).hexdigest(), 'guides': guides})
    return records


def site_routes(site):
    """Addresses below the site root that a static host answers directly."""
    folders = {p.parent.relative_to(site).as_posix() + '/' for p in site.rglob('index.html')}
    return {'' if route == './' else route for route in folders}


def read_routes(path=ROUTES):
    """Published addresses to keep, and `old -> new` lines for addresses that moved."""
    kept, moved = [], {}
    for line in path.read_text().splitlines():
        if not line.strip() or line.startswith('#'):
            continue
        old, arrow, new = (part.strip() for part in line.partition('->'))
        if old in kept or old in moved or not old.endswith('/') or bool(arrow) != bool(new):
            raise ValueError('Invalid or duplicate published route: ' + line)
        if arrow:
            moved[old] = new
        else:
            kept.append(old)
    return kept, moved


def redirect_page(target, title):
    return (f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
            f'<meta http-equiv="refresh" content="0; url={target}"><link rel="canonical" href="https://thorfuchs.github.io{target}">'
            f'<title>{html.escape(title)} · Swift-JSON</title><p><a href="{target}">Open {html.escape(title)}</a>.</p></html>')


def keep_routes(site, path=ROUTES):
    """Fail when a published address disappears; write a redirect for one that moved."""
    kept, moved = read_routes(path)
    present = site_routes(site)
    lost = [route for route in kept if route not in present]
    if lost:
        raise ValueError('Published routes are missing: ' + ', '.join(lost)
                         + '. Restore them or record `old -> new` in Documentation/Site/routes.txt')
    for old, new in moved.items():
        if old in present or new not in present:
            raise ValueError('Redirect replaces a page or has no target: ' + old + ' -> ' + new)
        page = site / old / 'index.html'
        page.parent.mkdir(parents=True, exist_ok=True)
        page.write_text(redirect_page(BASE_PATH + '/' + new, 'the new address'))
    return {'kept': len(kept), 'redirects': moved}


def verify_identity(site, build):
    """The landing page, DocC pages, source links and build-info.json name one source."""
    info = json.loads((site / 'build-info.json').read_text())
    if (info['channel'], info['source_version'], info['source_commit']) != (build.channel, build.version, build.commit):
        raise ValueError('build-info.json describes another source')
    page = (site / 'index.html').read_text()
    for name, value in (('channel', build.channel), ('version', build.version), ('commit', build.commit or '')):
        if f'<meta name="swift-json-docs:{name}" content="{value}">' not in page:
            raise ValueError('The landing page names another ' + name)
    label = '<span>' + html.escape(build.version_label) + '</span>'
    links = 0
    for catalog in info['catalogs']:
        for path in (site / catalog / 'documentation').rglob('*.html'):
            if label not in path.read_text():
                raise ValueError('Stale version in the DocC header: ' + path.relative_to(site).as_posix())
        for path in (site / catalog / 'data').rglob('*.json'):
            source = json.loads(path.read_text()).get('metadata', {}).get('remoteSource')
            if source is None:
                continue
            if not build.commit or not source['url'].startswith(f'{REPOSITORY}/blob/{build.commit}/Sources/'):
                raise ValueError('Source link to another commit: ' + source['url'])
            links += 1
    if build.commit and not links:
        raise ValueError('The references have no source links')
    return links


def assemble(output, catalogs, build, *, products, support, environment, tasks, kit, docc, receipt, info=None):
    """Turn compiled catalogs and checked examples into one verified static site."""
    site = output / 'site'
    if site.exists():
        shutil.rmtree(site)
    site.mkdir(parents=True)
    for product in products + support:
        command = list(docc) + ['process-archive', 'transform-for-static-hosting',
                                str(catalogs / (product + '.doccarchive')), '--output-path', str(site / product),
                                '--hosting-base-path', BASE_PATH + '/' + product]
        log = output / (product + '.log')
        with log.open('w') as stream:
            result = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT, timeout=180)
        receipt['transforms'].append({'product': product, 'command': [arg.replace(str(ROOT), '.') for arg in command],
                                      'exit_code': result.returncode, 'log': log.name,
                                      'log_sha256': hashlib.sha256(log.read_bytes()).hexdigest()})
        if result.returncode:
            raise ValueError('Native static-hosting transformation failed: ' + product)
        if not (site / product / 'documentation' / product.lower() / 'index.html').is_file():
            raise ValueError('Missing product root: ' + product)
        if product in products:
            install_guide_navigation_index(site / product, product)
            build.modules[product] = guide_titles(site / product, product)
        documentation_pages.dress_catalog(site / product, build)
        # DocC transforms its emitted routes but retains the original archive
        # root template. Make the product entry point an explicit static redirect.
        (site / product / 'index.html').write_text(
            redirect_page(f'{BASE_PATH}/{product}/documentation/{product.lower()}/', f'the {product} reference'))
    build.tasks, build.kit_version, build.kit_library = len(tasks), kit['kit_version'], kit['kit_library']
    build.routes = site_routes(site)
    pages = {'index.html': documentation_pages.landing(build), '404.html': documentation_pages.not_found_page(build),
             'developer/index.html': documentation_pages.developer_page(build, tasks), '.nojekyll': '',
             **{'gallery/inputs/' + name: text for name, text in build.gallery['inputs'].items()}}
    for name, text in pages.items():
        path = site / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    for name, source in documentation_pages.ASSETS.items():
        path = site / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(source.read_bytes())
    receipt['developer_guide_tasks'] = len(tasks)
    receipt['developer_guide_sha256'] = hashlib.sha256((site / 'developer/index.html').read_bytes()).hexdigest()
    receipt['gallery'] = {'version': build.gallery['version'],
                          'programs': {name: p['source_sha256'] for name, p in build.gallery['programs'].items()},
                          'commands': [c['id'] for c in build.gallery['commands']]}
    receipt['published_routes'] = keep_routes(site)
    release = build.release
    (site / 'build-info.json').write_text(json.dumps({
        'repository': REPOSITORY, 'source_commit': build.commit,
        'ci_run': REPOSITORY + '/actions/runs/' + os.environ['GITHUB_RUN_ID'] if os.environ.get('GITHUB_RUN_ID') else None,
        'swift': environment.get('swift'), 'sdk': environment.get('sdk'),
        'macos': environment.get('macos'), 'swift_language_mode': '6',
        'products': list(products), 'catalogs': list(products + support), 'channel': build.channel,
        'source_version': build.version,
        'latest_stable_observed': release['tag'] if release else None,
        'stable_release': release['release_url'] if release else None,
        'latest_release': release, 'tooling_commit': source_commit(),
        'gallery': receipt['gallery'], **(info or {})}, indent=2) + '\n')
    routes = sorted(site_routes(site))
    (site / 'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + ''.join('<url><loc>' + html.escape(SITE_URL + urllib.parse.quote(route, safe='/')) + '</loc></url>\n' for route in routes) + '</urlset>\n')
    (site / 'robots.txt').write_text('User-agent: *\nAllow: /\nSitemap: ' + SITE_URL + 'sitemap.xml\n')
    receipt['navigator_indexes'] = verify_navigation_indexes(site, products)
    receipt['local_links_verified'] = verify_site(site)
    receipt['source_links_verified'] = verify_identity(site, build)
    receipt['static_routes'] = len(routes)
    paths = sorted(p for p in site.rglob('*') if p.is_file())
    manifest = output / 'site.MANIFEST.sha256'
    manifest.write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest() + '  ' + p.relative_to(site).as_posix() + '\n' for p in paths))
    receipt['site_files'] = len(paths)
    receipt['site_manifest'] = manifest.name
    receipt['site_manifest_sha256'] = hashlib.sha256(manifest.read_bytes()).hexdigest()


def main():
    """Assemble the candidate site of this checkout; the docs lane ran its qualification."""
    output = ROOT / '.build/handoff/pages'
    output.mkdir(parents=True, exist_ok=True)
    receipt = {'schema_version': 1, 'status': 'failed', 'site_url': SITE_URL, 'channel': 'development',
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
        commit = source_commit()
        receipt['source_commit'] = commit
        gallery = documentation_gallery.run(ROOT, output / 'gallery')
        build = documentation_pages.Build('development', source_version(), commit, release, gallery)
        assemble(output, catalogs, build, products=PRODUCTS, support=CATALOGS[len(PRODUCTS):],
                 environment=receipt['environment'], tasks=check_developer_guide(), kit=developer_kit(ROOT),
                 docc=('xcrun', 'docc'), receipt=receipt)
        receipt['status'] = 'passed'
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        receipt['error'] = str(error)
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt, indent=2))
    return 0 if receipt['status'] == 'passed' else 1


if __name__ == '__main__':
    sys.exit(main())
