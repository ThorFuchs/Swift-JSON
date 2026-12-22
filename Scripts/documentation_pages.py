#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Render the landing page, guide shell and DocC header of the documentation site.

The page design in Documentation/Site and the template rules are adapted from Swift Math
Engine (Docs/Site and Scripts/Docs/site.py at commit 670ed0f, Apache-2.0). Everything
that names a version, commit or output is a placeholder filled from the documented
source; an unknown placeholder, a missing route or an unobserved output is an error.
"""
import dataclasses
import datetime
import html
import json
import pathlib
import re

from developer_guide import TIERS

ROOT = pathlib.Path(__file__).resolve().parents[1]
DESIGN = ROOT / 'Documentation/Site'
REPOSITORY = 'https://github.com/ThorFuchs/Swift-JSON'
BASE_PATH = '/Swift-JSON'
SITE_URL = 'https://thorfuchs.github.io' + BASE_PATH + '/'
PLACEHOLDER = re.compile(r'\{\{(.+?)\}\}')
WORDS = ('no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve',
         'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen', 'twenty')
ASSETS = {'assets/site.css': DESIGN / 'site.css', 'assets/site.js': DESIGN / 'site.js',
          'assets/favicon.svg': DESIGN / 'favicon.svg',
          'assets/identity/light.svg': ROOT / 'Documentation/Identity/compact/light.svg',
          'assets/identity/dark.svg': ROOT / 'Documentation/Identity/compact/dark.svg'}


def esc(text):
    return html.escape(str(text), quote=True)


def number_word(count):
    return WORDS[count] if count < len(WORDS) else str(count)


@dataclasses.dataclass
class Build:
    """What one site documents. `stable` sites come from a release tag, all others are previews."""
    channel: str
    version: str
    commit: str = None
    release: dict = None
    gallery: dict = None
    modules: dict = dataclasses.field(default_factory=dict)
    tasks: int = 0
    kit_version: str = ''
    kit_library: str = ''
    routes: set = None

    def __post_init__(self):
        if self.channel not in ('stable', 'development'):
            raise ValueError('Unknown documentation channel: ' + self.channel)
        if self.channel == 'stable' and (not self.release or not self.commit or self.release['version'] != self.version):
            raise ValueError('A stable site needs its own release and commit: ' + self.version)

    @property
    def stable(self):
        return self.channel == 'stable'

    @property
    def ref(self):
        return self.commit or 'main'

    @property
    def version_text(self):
        if self.stable:
            return 'version ' + self.version
        return f'unreleased source {self.version}' + (f' ({self.commit[:7]})' if self.commit else '')

    @property
    def version_label(self):
        return f'Documentation for {self.version}' if self.stable else 'Preview of ' + self.version_text

    def route(self, path):
        if self.routes is not None and path not in self.routes:
            raise ValueError('Missing documentation route: ' + path)
        return BASE_PATH + '/' + path


def substitute(text, resolve):
    def value(match):
        result = resolve(match.group(1))
        if result is None:
            raise ValueError('Unknown placeholder: ' + match.group(0))
        return result
    return PLACEHOLDER.sub(value, text)


# Shared page parts

def site_header(build):
    links = (('#get-started', 'Get started'), ('#capabilities', 'Capabilities'), ('#gallery', 'Gallery'),
             ('#reference', 'API reference'), ('developer/', 'Developer guide'), ('#family', 'Family'))
    nav = '\n'.join(f'      <a href="{BASE_PATH}/{path}">{title}</a>' for path, title in links)
    return f'''<header class="top">
  <div class="wrap top-row">
    <a class="brand" href="{BASE_PATH}/" aria-label="Swift JSON, home">
      <span class="brand-mark" aria-hidden="true">{{}}</span>
      <span class="brand-name">Swift <span>JSON</span></span>
    </a>
    <button class="nav-toggle" type="button" aria-expanded="false" aria-controls="site-nav">Menu</button>
    <nav id="site-nav" class="site-nav" aria-label="Site">
{nav}
      <a href="{REPOSITORY}">GitHub</a>
    </nav>
  </div>
</header>'''


def preview_banner(build):
    if build.stable:
        return ''
    source = (f'revision <a href="{REPOSITORY}/tree/{build.commit}"><code>{build.commit[:7]}</code></a>'
              if build.commit else 'a local checkout')
    stable = (f'The latest stable release is <a href="{esc(build.release["release_url"])}">{esc(build.release["version"])}</a>.'
              if build.release else f'See the <a href="{REPOSITORY}/releases/latest">latest stable release</a>.')
    return (f'<div class="preview-banner" role="note">\n  <div class="wrap"><strong>Preview.</strong> This site documents '
            f'{source} of unreleased source {esc(build.version)}, not a published release. {stable}</div>\n</div>')


def site_footer(build):
    source = f'<a href="{REPOSITORY}/tree/{build.commit}"><code>{build.commit[:7]}</code></a>' if build.commit else 'a local checkout'
    if build.stable:
        text = f'Documentation for Swift JSON <a href="{esc(build.release["release_url"])}">{esc(build.version)}</a>, built from {source}.'
    else:
        text = f'Preview of unreleased Swift JSON {esc(build.version)}, built from {source}.'
    blob = f'{REPOSITORY}/blob/{build.ref}'
    return f'''<footer class="foot">
  <div class="wrap foot-grid">
    <p>{text} Released under the <a href="{blob}/LICENSE">Apache License 2.0</a>. Design shared with <a href="https://thorfuchs.github.io/Swift-Math-Engine/">Swift Math Engine</a>.</p>
    <p><a href="{REPOSITORY}">Source</a> · <a href="{REPOSITORY}/releases">Releases</a> · <a href="{blob}/CHANGELOG.md">Changelog</a> · <a href="{REPOSITORY}/issues">Support</a> · <a href="{REPOSITORY}/security/advisories/new">Report a vulnerability</a> · <a href="{BASE_PATH}/build-info.json">Build information</a></p>
  </div>
</footer>'''


def page(build, title, description, path, body):
    """A page of the site outside the landing page, with the same header, styles and footer."""
    return f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)} · Swift JSON</title>
<meta name="description" content="{esc(description)}">
<meta name="color-scheme" content="light dark">
<link rel="canonical" href="{SITE_URL}{path}">
<link rel="icon" href="{BASE_PATH}/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="{BASE_PATH}/assets/site.css">
<script src="{BASE_PATH}/assets/site.js" defer></script>
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
{site_header(build)}
{preview_banner(build)}
<main id="main" class="page"><div class="wrap">
{body}
</div></main>
{site_footer(build)}
</body>
</html>
'''


def not_found_page(build):
    return page(build, 'Page not found', 'This address is not part of the Swift JSON documentation.', '404.html',
                f'''<h1>Page not found</h1>
<p class="lead">This address is not part of the documentation for {esc(build.version_text)}. The page may have moved between releases.</p>
<p class="actions"><a class="button primary" href="{BASE_PATH}/">Home</a> <a class="button" href="{BASE_PATH}/#reference">API reference</a></p>''')


def package_line(build):
    requirement = (f'from: "{build.version}"' if build.stable
                   else f'revision: "{build.commit}"' if build.commit else 'branch: "main"')
    return f'.package(url: "{REPOSITORY}.git", {requirement})'


# Landing page

def panel(title, text, kind='', copy=None, link=None):
    control = (f'<button class="copy" type="button" data-copy="{copy}" aria-label="Copy {esc(title)}">Copy</button>' if copy
               else f'<a href="{link}" download>Download</a>' if link else '')
    ident = f' id="{copy}"' if copy else ''
    return (f'<div class="panel{" " + kind if kind else ""}"><header>{esc(title)}{control}</header>'
            f'<pre{ident} tabindex="0" role="region" aria-label="{esc(title)}"><code>{esc(text.rstrip())}</code></pre></div>')


class Landing:
    def __init__(self, build, design=DESIGN):
        self.build = build
        self.design = design
        self.content = json.loads((design / 'site.json').read_text())
        self.used = set()

    def render(self):
        build = self.build
        blob = f'{REPOSITORY}/blob/{build.ref}'
        self.values = {
            'base': BASE_PATH, 'site_url': SITE_URL, 'channel': build.channel, 'version': esc(build.version),
            'commit': build.commit or '', 'version_text': esc(build.version_text), 'source_blob': blob,
            'site_header': site_header(build), 'site_footer': site_footer(build), 'preview_banner': preview_banner(build),
            'module_count': number_word(len(build.modules)).capitalize(), 'task_count': str(build.tasks),
            'package_line': esc(package_line(build)), 'release_facts': self.release_facts(),
            'kit_version': esc(build.kit_version), 'kit_library': esc(build.kit_library),
            'module_groups': self.module_groups(), 'frozen_reference': self.frozen_reference(), 'family': self.family(),
            'cli_setup': esc(self.cli_setup()), 'commands': self.commands()}
        text = substitute((self.design / 'index.html').read_text(), self.resolve)
        shown = set(build.gallery['programs']) | set(build.gallery['inputs'])
        if shown - self.used:
            raise ValueError('Gallery examples missing from the page: ' + ', '.join(sorted(shown - self.used)))
        return text

    def resolve(self, key):
        if key in self.values:
            return self.values[key]
        kind, _, name = key.partition(':')
        programs, inputs = self.build.gallery['programs'], self.build.gallery['inputs']
        if kind == 'module':
            return self.build.route(f'{name}/documentation/{name.lower()}/')
        if kind == 'guide':
            module, slug = name.split('/')
            return self.build.route(f'{module}/documentation/documentation/{slug}/')
        if kind == 'symbol':
            module, symbol = name.split('/', 1)
            return self.build.route(f'{module}/documentation/{module.lower()}/{symbol}/')
        if kind == 'input' and name in inputs:
            self.used.add(name)
            return panel(name, inputs[name], link=f'{BASE_PATH}/gallery/inputs/{name}')
        if kind in ('code', 'program', 'output') and name in programs:
            self.used.add(name)
            if kind == 'code':
                return esc(programs[name]['source'].rstrip())
            if kind == 'program':
                return panel(name + '.swift', programs[name]['source'], copy='program-' + name.lower())
            return panel('Output', programs[name]['output'], 'output')
        if kind == 'observed':
            program, _, text = name.partition(':')
            if program not in programs or text not in programs[program]['output']:
                raise ValueError('Text is not in the observed output: ' + name)
            return f'<code>{esc(text)}</code>'
        return None

    def release_facts(self):
        build = self.build
        facts = []
        if build.stable:
            day = datetime.datetime.fromisoformat(build.release['published_at'].replace('Z', '+00:00'))
            facts += [('Version', f'<a href="{esc(build.release["release_url"])}">{esc(build.version)}</a>'),
                      ('Released', f'{day.day} {day.strftime("%B %Y")}')]
        else:
            facts.append(('Source version', esc(build.version) + ', unreleased'))
        if build.commit:
            facts.append(('Commit', f'<a href="{REPOSITORY}/tree/{build.commit}"><code>{build.commit[:7]}</code></a>'))
        facts.append(('License', f'<a href="{REPOSITORY}/blob/{build.ref}/LICENSE">Apache 2.0</a>'))
        return '\n'.join(f'        <div><dt>{name}</dt><dd>{value}</dd></div>' for name, value in facts)

    def module_groups(self):
        listed = [m['name'] for g in self.content['groups'] for m in g['modules']]
        if len(listed) != len(set(listed)) or set(self.build.modules) - set(listed):
            raise ValueError('Modules without exactly one navigation entry: '
                             + ', '.join(sorted(set(self.build.modules) - set(listed))) or 'duplicate')
        out = []
        for group in self.content['groups']:
            cards = [self.card(m) for m in group['modules'] if m['name'] in self.build.modules]
            if cards:
                out.append(f'    <h3 class="group" id="reference-{group["id"]}">{esc(group["title"])}</h3>\n'
                           f'    <p>{esc(group["summary"])}</p>\n    <ul class="modules">\n' + '\n'.join(cards) + '\n    </ul>')
        support = self.content['support']
        name = support['name']
        out.append('    <h3 class="group">More</h3>\n    <p>'
                   f'<a href="{self.build.route(f"{name}/documentation/{name.lower()}/")}">{name}</a>: {esc(support["text"])}</p>')
        return '\n'.join(out)

    def family(self):
        owner, host = REPOSITORY.rsplit('/', 1)[0], SITE_URL.removesuffix(BASE_PATH + '/')
        cards = [f'      <li><a class="name" href="{host}/{esc(p["repository"])}/">{esc(p["name"])}</a><p>{esc(p["text"])}</p>'
                 f'<p class="meta"><a href="{owner}/{esc(p["repository"])}">Source<span class="visually-hidden"> of {esc(p["name"])}</span> on GitHub</a></p></li>'
                 for p in self.content['family']]
        return '    <ul class="modules family">\n' + '\n'.join(cards) + '\n    </ul>'

    def card(self, module):
        name = module['name']
        route = self.build.route(f'{name}/documentation/{name.lower()}/')
        meta = f'<p class="meta">Import <code>{name}</code>'
        if 'entry' in module:
            entry = self.build.route(f'{name}/documentation/{name.lower()}/{module["entry"].lower()}/')
            meta += f' · start with <a href="{entry}"><code>{module["entry"]}</code></a>'
        guides = self.build.modules[name]
        links = ''.join(f'<li><a href="{self.build.route(f"{name}/documentation/documentation/{g[0]}/")}">{esc(g[1])}</a></li>' for g in guides)
        details = (f'<details><summary>{len(guides)} guide{"" if len(guides) == 1 else "s"}<span class="visually-hidden"> for {name}</span></summary><ul>{links}</ul></details>'
                   if guides else '')
        return (f'      <li><a class="name" href="{route}">{name}</a><p>{esc(module["text"])}</p>{meta}</p>{details}</li>')

    def frozen_reference(self):
        release = self.build.release
        if not release or not release['documentation_url']:
            return ''
        return (f'<p class="note">For offline use, <a href="{esc(release["documentation_url"])}">download the compiled DocC catalogs of '
                f'{esc(release["version"])}</a> and open them in Xcode.</p>')

    def cli_setup(self):
        build = self.build
        if build.stable:
            files = ','.join(sorted(build.gallery['inputs']))
            return (f'git clone --depth 1 --branch {build.release["tag"]} {REPOSITORY}.git\n'
                    'swift build -c release --package-path Swift-JSON --product swift-json\n'
                    'export PATH="$(swift build -c release --package-path Swift-JSON --show-bin-path):$PATH"\n'
                    f'curl --remote-name-all "{SITE_URL}gallery/inputs/{{{files}}}"')
        return (f'git clone {REPOSITORY}.git\n'
                + (f'git -C Swift-JSON checkout {build.commit}\n' if build.commit else '')
                + 'swift build -c release --package-path Swift-JSON --product swift-json\n'
                'export PATH="$(swift build -c release --package-path Swift-JSON --show-bin-path):$PATH"\n'
                'cd Swift-JSON/Examples/Gallery/Inputs')

    def commands(self):
        out = []
        for command in self.build.gallery['commands']:
            label = esc(command['title'])
            out.append(f'        <div class="panel"><header>{label}<span>exit status {command["exit"]}</span></header>'
                       f'<pre class="command"><code><span class="prompt" aria-hidden="true">$ </span>{esc(command["command"])}</code></pre>'
                       f'<pre tabindex="0" role="region" aria-label="Output: {label}"><code>{esc(command["output"].rstrip())}</code></pre></div>')
        return '\n'.join(out)


def landing(build):
    return Landing(build).render()


# Developer guide

def developer_page(build, tasks):
    """The task guide, from the documented source's own registry and executable examples."""
    chooser, sections = [], []
    for tier, intro in TIERS.items():
        selected = [t for t in tasks if t['tier'] == tier]
        chooser.append(f'<div><h3><a href="#{tier.lower()}">{tier}</a></h3><ul>'
                       + ''.join(f'<li><a href="#{esc(t["id"])}">{esc(t["title"])}</a></li>' for t in selected) + '</ul></div>')
        articles = ''.join(developer_task(build, t) for t in selected)
        sections.append(f'<section id="{tier.lower()}" class="task-tier"><h2>{tier}</h2><p>{esc(intro)}</p>{articles}</section>')
    guide = f'{REPOSITORY}/blob/{build.ref}/Documentation/DeveloperGuide/README.md'
    return page(build, 'Developer guide', f'{len(tasks)} Swift JSON tasks as complete programs.', 'developer/',
                f'''<h1>Developer guide</h1>
<p class="lead">{len(tasks)} tasks, each with a complete program that you can paste into an executable target. The programs come from {esc(build.version_text)}.</p>
<p>Add the package, then give your target only the products a task names:</p>
<div class="code"><button class="copy" type="button" data-copy="package-line" aria-label="Copy the package dependency">Copy</button><pre id="package-line" tabindex="0" role="region" aria-label="Package dependency"><code>{esc(package_line(build))}</code></pre></div>
<p class="note">Not sure which library fits? The <a href="{guide}">full guide</a> has tables for choosing a selection, streaming or rendering operation.</p>
<h2>Choose a task</h2>
<nav class="tiers" aria-label="Task chooser">{"".join(chooser)}</nav>
{"".join(sections)}''')


def developer_task(build, task):
    ident, owner = esc(task['id']), task['owner']
    tasks_route = build.route(f'{owner}/documentation/documentation/developertasks/')
    route = build.route(f'{owner}/documentation/documentation/{task["guide"].lower()}/')
    products = ', '.join(f'<code>{esc(p)}</code>' for p in task['products'])
    title = esc(task['title'])
    return (f'<article class="task" id="{ident}"><h3>{title}</h3><p class="products">Products: {products}</p>'
            f'<p>{esc(task["description"])}</p><details><summary>Complete Swift program</summary>'
            f'<div class="code"><button class="copy" type="button" data-copy="code-{ident}" aria-label="Copy the program: {title}">Copy</button>'
            f'<pre id="code-{ident}" tabindex="0" role="region" aria-label="Program: {title}"><code>{esc(task["source"].rstrip())}</code></pre></div></details>'
            f'<p><strong>Good to know.</strong> {esc(task["boundary"])}</p>'
            f'<p class="links"><a href="{route}">Read the guide</a> · <a href="{tasks_route}">All {owner} tasks</a></p></article>')


# DocC integration

def source_links(commit, checkout):
    """DocC arguments that link every declaration to its line in the documented commit."""
    if not commit:
        return []
    return ['--source-service', 'github', '--source-service-base-url', f'{REPOSITORY}/blob/{commit}',
            '--checkout-path', str(checkout)]


def docc_header(build):
    values = {'base': BASE_PATH, 'version_label': esc(build.version_label), 'repo_url': REPOSITORY}
    return substitute((DESIGN / 'docc-header.html').read_text(), values.get)


def merge(base, over):
    result = dict(base)
    for key, value in over.items():
        result[key] = merge(result[key], value) if isinstance(value, dict) and isinstance(result.get(key), dict) else value
    return result


def dress_catalog(root, build):
    """Add the site's bar above DocC's navigation, and its colors, to one hosted catalog."""
    theme = root / 'theme-settings.json'
    own = json.loads(theme.read_text()) if theme.is_file() else {}
    theme.write_text(json.dumps(merge(own, json.loads((DESIGN / 'theme-settings.json').read_text())), indent=2) + '\n')
    template = '<template id="custom-header">' + docc_header(build) + '</template>'
    count = 0
    for path in root.rglob('*.html'):
        text = path.read_text()
        if 'id="custom-header"' in text:
            raise ValueError('Catalog already has a custom header: ' + root.name)
        text, changed = re.subn(r'(<body[^>]*>)', lambda m: m.group(1) + template, text, count=1)
        if not changed:
            raise ValueError('DocC page without a body: ' + path.name)
        path.write_text(text)
        count += 1
    return count
