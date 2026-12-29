#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Derive the expected Swift Testing functions from the test sources.

CI compares the functions a `swift test` run reports in its event stream with
this inventory, so adding, renaming or removing a test needs no hand-maintained
count. A test that exists in source but does not run (excluded by a build
condition, an unbuilt target or a too-narrow filter) still fails CI.

The reader strips comments and string literals, evaluates `#if` blocks for one
platform and reads every `@Test` function. An unknown build condition is an
error rather than a guess: add it to PLATFORMS.
"""
import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]

APPLE_FRAMEWORKS = ('AppKit', 'FoundationModels', 'PDFKit', 'WebKit', 'CoreTransferable', 'UniformTypeIdentifiers')
PLATFORMS = {
    'macos': {'os': {'macOS'}, 'arch': {'arm64', 'x86_64'},
              'canImport': {'Dispatch', 'Foundation', 'Darwin', *APPLE_FRAMEWORKS}},
    'linux': {'os': {'Linux'}, 'arch': {'arm64', 'x86_64'},
              'canImport': {'Dispatch', 'Foundation', 'Glibc'}},
    'wasi': {'os': {'WASI'}, 'arch': {'wasm32'}, 'canImport': {'Foundation', 'WASILibc'}},
}
KNOWN_IMPORTS = {'Dispatch', 'Foundation', 'Darwin', 'Glibc', 'WASILibc', 'UIKit', *APPLE_FRAMEWORKS}
KNOWN_OS = {'macOS', 'iOS', 'tvOS', 'watchOS', 'visionOS', 'Linux', 'Windows', 'WASI'}
KNOWN_ARCH = {'arm64', 'x86_64', 'wasm32', 'arm64_32', 'i386', 'arm'}


def host_platform():
    return {'darwin': 'macos', 'linux': 'linux', 'wasi': 'wasi'}.get(sys.platform, sys.platform)


def strip_code(text):
    """Blank out comments and string literals, keeping line structure."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith('//', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if text.startswith('/*', i):
            depth, i = 1, i + 2
            while i < n and depth:
                if text.startswith('/*', i): depth, i = depth + 1, i + 2
                elif text.startswith('*/', i): depth, i = depth - 1, i + 2
                else:
                    if text[i] == '\n': out.append('\n')
                    i += 1
            continue
        # A multi-line delimiter is only one when the line ends after it.
        m = re.match(r'(#*)("""(?=[ \t]*\n)|")', text[i:i + 64])
        if m and (c == '"' or c == '#'):
            hashes, quote = m.group(1), m.group(2)
            close = quote + hashes
            j = i + len(m.group(0))
            while j < n:
                if not hashes and text[j] == '\\':
                    if quote == '"' and text.startswith('\\(', j):
                        # Interpolation: skip to the matching parenthesis.
                        depth, j = 1, j + 2
                        while j < n and depth:
                            depth += {'(': 1, ')': -1}.get(text[j], 0)
                            j += 1
                        continue
                    j += 2
                    continue
                if text.startswith(close, j):
                    break
                if text[j] == '\n' and quote == '"':
                    raise ValueError('Unterminated string literal')
                j += 1
            out.append('""' + '\n' * text.count('\n', i, j))
            i = j + len(close)
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def evaluate(condition, platform):
    facts = PLATFORMS[platform]

    def atom(match):
        kind, value = match.group(1), match.group(2).strip()
        known = {'os': KNOWN_OS, 'arch': KNOWN_ARCH, 'canImport': KNOWN_IMPORTS}[kind]
        if value not in known:
            raise ValueError('Unknown build condition %s(%s): add it to Scripts/test_inventory.py' % (kind, value))
        return ' True ' if value in facts[kind] else ' False '

    expression = re.sub(r'\b(os|arch|canImport)\(([^)]*)\)', atom, condition)
    expression = expression.replace('&&', ' and ').replace('||', ' or ').replace('!', ' not ')
    if not re.fullmatch(r'[\s()]*(?:(?:True|False|and|or|not)[\s()]*)+', expression):
        raise ValueError('Unsupported build condition: #if ' + condition)
    return eval(expression, {'__builtins__': {}})


def active_source(text, platform):
    """Return the code with inactive #if branches blanked out."""
    lines = strip_code(text).split('\n')
    stack = []  # (parent_active, branch_taken, active)
    for index, line in enumerate(lines):
        directive = re.match(r'\s*#(if|elseif|else|endif)\b(.*)', line)
        active = all(frame[2] for frame in stack)
        if directive:
            kind, rest = directive.group(1), directive.group(2).strip()
            if kind == 'if':
                value = evaluate(rest, platform) if active else False
                stack.append((active, value, active and value))
            elif kind == 'elseif':
                parent, taken, _ = stack.pop()
                value = not taken and parent and evaluate(rest, platform)
                stack.append((parent, taken or value, value))
            elif kind == 'else':
                parent, taken, _ = stack.pop()
                stack.append((parent, True, parent and not taken))
            else:
                stack.pop()
            lines[index] = ''
        elif not active:
            lines[index] = ''
    if stack:
        raise ValueError('Unbalanced #if')
    return '\n'.join(lines)


def skip_balanced(code, start):
    """code[start] is an opening parenthesis; return the index after its match."""
    depth, i = 0, start
    while i < len(code):
        depth += {'(': 1, ')': -1, '[': 1, ']': -1}.get(code[i], 0)
        i += 1
        if depth == 0:
            return i
    raise ValueError('Unbalanced parentheses')


def split_top_level(text):
    parts, depth, current = [], 0, ''
    for c in text:
        if c in '([<{': depth += 1
        elif c in ')]>}': depth -= 1
        if c == ',' and depth == 0:
            parts.append(current)
            current = ''
        else:
            current += c
    if current.strip():
        parts.append(current)
    return parts


TEST_DECLARATION = re.compile(r'@Test\b')
FUNCTION = re.compile(r'\bfunc\s+(`?)([A-Za-z_][A-Za-z0-9_]*)\1\s*(<[^>]*>)?\s*\(')


def functions_in(code):
    """Yield (name, parameterized) for every @Test function in active code."""
    for match in TEST_DECLARATION.finditer(code):
        i = match.end()
        parameterized = False
        while i < len(code) and code[i] in ' \t': i += 1
        if i < len(code) and code[i] == '(':
            end = skip_balanced(code, i)
            parameterized = re.search(r'\barguments\s*:', code[i:end]) is not None
            i = end
        function = FUNCTION.search(code, i)
        if function is None or re.search(r'[{}]', code[i:function.start()]):
            raise ValueError('@Test without a following function declaration')
        open_paren = function.end() - 1
        parameters = code[open_paren + 1:skip_balanced(code, open_paren) - 1]
        labels = []
        for parameter in split_top_level(parameters):
            names = parameter.split(':', 1)[0].split()
            names = [n for n in names if n not in ('isolated', 'sending', 'borrowing', 'consuming', 'inout')]
            labels.append(names[0] + ':')
        yield function.group(2) + '(' + ''.join(labels) + ')', parameterized


def test_targets(root):
    """Test target directories under Tests/ that hold Swift Testing functions."""
    for directory in sorted((root / 'Tests').iterdir()):
        if directory.is_dir() and directory.name.endswith('Tests'):
            yield directory


def inventory(platform=None, root=ROOT, targets=None):
    """Map 'Module.function(labels:)' to whether it is parameterized."""
    platform = platform or host_platform()
    if platform not in PLATFORMS:
        raise ValueError('No test inventory platform for ' + platform)
    result = {}
    directories = [root / path for path in targets] if targets else list(test_targets(root))
    for directory in directories:
        module = directory.name
        for path in sorted(directory.rglob('*.swift')):
            try:
                code = active_source(path.read_text(), platform)
                found = list(functions_in(code))
            except ValueError as error:
                raise ValueError('%s: %s' % (path.relative_to(root).as_posix(), error)) from None
            for name, parameterized in found:
                key = module + '.' + name
                if key in result:
                    raise ValueError('Duplicate test function name ' + key)
                result[key] = parameterized
    return result


def platform_counts(platform, root=ROOT, exclude=()):
    """Functions per test module for one platform."""
    counts = {}
    for name in inventory(platform, root):
        module = name.split('.')[0]
        if module not in exclude:
            counts[module] = counts.get(module, 0) + 1
    return dict(sorted(counts.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--platform', choices=sorted(PLATFORMS), default=host_platform())
    parser.add_argument('--names', action='store_true', help='print every function instead of counts')
    args = parser.parse_args()
    found = inventory(args.platform)
    if args.names:
        print('\n'.join(sorted(found)))
        return 0
    counts = platform_counts(args.platform)
    print(json.dumps({'platform': args.platform, 'functions': len(found),
                      'parameterized': sum(found.values()), 'modules': counts}, indent=2, sort_keys=True))
    return 0


if __name__ == '__main__':
    sys.exit(main())
