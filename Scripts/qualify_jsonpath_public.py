#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Independent SwiftPM JSONPath consumer and exact public compiler surface."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = 'Tools/JSONPathQualification'
CASES = ('exact', 'occurrences', 'locations', 'reports', 'typed-errors', 'limits', 'cancellation', 'concurrent-reuse')
PUBLIC = frozenset('''CompiledJSONPath
JSONPathCompilationFailure
JSONPathCompilationFailure.Reason
JSONPathCompilationFailure.Reason.integerOutOfRange
JSONPathCompilationFailure.Reason.invalidSyntax
JSONPathCompilationFailure.Reason.nestingLimit
JSONPathCompilationFailure.byteOffset
JSONPathCompilationFailure.reason
JSONPathCompiler
JSONPathCompiler.compile(_:)
JSONPathCompiler.compileWithReport(_:)
JSONPathCompiler.init(limits:)
JSONPathCompiler.limits
JSONPathEvaluator
JSONPathEvaluator.evaluate(_:using:)
JSONPathEvaluator.evaluateWithReport(_:using:)
JSONPathEvaluator.init(limits:)
JSONPathEvaluator.limits
JSONPathMatch
JSONPathMatch.location
JSONPathMatch.normalizedPath
JSONPathMatch.value'''.splitlines())
PROBES = {
    'ast': ('import JSONPath\nlet x = JSONPathPlan.self\n', "cannot find 'JSONPathPlan' in scope"),
    'selector': ('import JSONPath\nlet x = JSONPathSelector.self\n', "cannot find 'JSONPathSelector' in scope"),
    'predicate': ('import JSONPath\nlet x = JSONPathPredicate.self\n', "cannot find 'JSONPathPredicate' in scope"),
    'forge': ('import JSONPath\nlet x = CompiledJSONPath()\n', "'CompiledJSONPath' initializer is inaccessible"),
    'storage': ('import JSONPath\nfunc f(_ p: CompiledJSONPath) { _ = p.plan }\n', "'plan' is inaccessible"),
    'mutable': ('import JSONPath\nfunc f(_ p: inout JSONPathMatch) { p.normalizedPath = "$" }\n', "'normalizedPath' is a 'let' constant"),
    'observer': ('import JSON\nimport JSONPath\nfunc f(_ e: JSONPathEvaluator, _ r: JSON, _ p: CompiledJSONPath) throws { _ = try e.evaluate(r, using: p, evaluationCheckpointObserver: { _ in }) }\n', "extra argument 'evaluationCheckpointObserver' in call"),
    'core': ('import JSON\nlet x = JSONPathCompiler.self\n', "cannot find 'JSONPathCompiler' in scope"),
    'regex': ('import JSONPath\nlet x = RegexCompiler.self\n', "cannot find 'RegexCompiler' in scope"),
    'meter': ('import JSONPath\nlet x = JSONWorkMeter.self\n', "cannot find 'JSONWorkMeter' in scope"),
}
MARKER = 'JSONPATH_PUBLIC_API passed configurations=2 cases=16 authored_symbols=22 negative_probes=20'


# Compiler-synthesized / inherited members observed on the admitted surface.
# RawRepresentable's implicit initializer has no SYNTHESIZED marker in its USR.
SYNTHESIZED = frozenset((
    'JSONPathCompilationFailure.localizedDescription',
    'JSONPathCompilationFailure.!=(_:_:)',
    'JSONPathCompilationFailure.Reason.hashValue',
    'JSONPathCompilationFailure.Reason.hash(into:)',
    'JSONPathCompilationFailure.Reason.!=(_:_:)',
    'JSONPathCompilationFailure.Reason.init(rawValue:)',
))


def graph_identity(data):
    # Swift 6.4 optimized modules omit all source locations. Compare the
    # actual compiler declaration identities and signatures, not locations.
    fields = ('identifier', 'kind', 'accessLevel', 'declarationFragments', 'functionSignature', 'swiftGenerics')
    return {'.'.join(symbol['pathComponents']): {key: symbol.get(key) for key in fields}
            for symbol in data['symbols']}


def verify_graph(data, require_locations=True, reference=None):
    if data['module']['name'] != 'JSONPath':
        raise ValueError('Wrong JSONPath symbol graph module')
    all_symbols = data['symbols']
    paths = ['.'.join(symbol['pathComponents']) for symbol in all_symbols]
    identifiers = [symbol['identifier']['precise'] for symbol in all_symbols]
    if (len(paths) != len(PUBLIC | SYNTHESIZED) or set(paths) != PUBLIC | SYNTHESIZED
            or len(set(identifiers)) != len(identifiers)
            or any(symbol['accessLevel'] != 'public' for symbol in all_symbols)):
        raise ValueError('JSONPath exact public inventory differs: ' + str(sorted(set(paths) ^ (PUBLIC | SYNTHESIZED))))
    authored = [symbol for symbol, path in zip(all_symbols, paths) if path in PUBLIC]
    if require_locations and any(not symbol.get('location') for symbol in authored):
        raise ValueError('JSONPath debug authored source location missing')
    for symbol, path in zip(all_symbols, paths):
        if path in SYNTHESIZED:
            if symbol.get('location') or (path != 'JSONPathCompilationFailure.Reason.init(rawValue:)'
                    and '::SYNTHESIZED::' not in symbol['identifier']['precise']):
                raise ValueError('Unexpected authored or nonsynthesized declaration: ' + path)
    if not require_locations and reference is None:
        raise ValueError('Location-independent graph requires verified debug reference')
    if reference is not None and graph_identity(data) != reference:
        raise ValueError('JSONPath Debug/Release declaration identity or signature differs')
    paths = ['.'.join(symbol['pathComponents']) for symbol in authored]
    for symbol in authored:
        comment = '\n'.join(line['text'] for line in symbol.get('docComment', {}).get('lines', []))
        if not comment.strip():
            raise ValueError('Missing JSONPath documentation: ' + '.'.join(symbol['pathComponents']))
        for parameter in symbol.get('functionSignature', {}).get('parameters', []):
            name = parameter.get('internalName', parameter['name'])
            if not re.search(r'^\s*- (?:Parameter )?' + re.escape(name) + r':\s*\S', comment, re.M):
                raise ValueError('Missing JSONPath parameter documentation: ' + name)
    return sorted(paths)


def verify_consumer(text):
    ids = re.findall(r'^JSONPATH_PUBLIC_CHECK (\S+) passed$', text, re.M)
    if tuple(ids) != CASES or text.splitlines().count('JSONPATH_PUBLIC_CONSUMER passed cases=8') != 1:
        raise ValueError('Incomplete or duplicate JSONPath public consumer cases')
    return ids


def verify_negative(code, text, expected):
    diagnostics = re.findall(r': error: ([^\n]+)', text)
    return (code > 0 and not any(marker in text for marker in ('Stack dump:', 'Assertion failed', 'fatal error encountered during compilation'))
            and any(expected in diagnostic for diagnostic in diagnostics)
            and not any('no such module' in d or 'could not build' in d for d in diagnostics))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True)
    out = ROOT / parser.parse_args().output
    out.mkdir(parents=True, exist_ok=True)
    receipt = dict(status='failed', commands=[], configurations={})

    def save():
        (out / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')

    def run(name, command, expected=None):
        result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=1800)
        text = result.stdout + result.stderr
        log = out / (name + '.log')
        log.write_text(text.replace(str(ROOT), '.'))
        passed = result.returncode == 0 if expected is None else verify_negative(result.returncode, text, expected)
        receipt['commands'].append(dict(name=name, command=command, exit_code=result.returncode, passed=passed,
            expected_diagnostic=expected, log=log.name, sha256=hashlib.sha256(log.read_bytes()).hexdigest()))
        save()
        if not passed:
            raise ValueError('Unexpected compiler/consumer outcome: ' + name)
        return result.stdout

    try:
        target = json.loads(run('target-info', ['swift', '-print-target-info']))['target']['triple']
        sdk = []
        if sys.platform == 'darwin':
            sdk = ['-sdk', run('macos-sdk', ['xcrun', '--sdk', 'macosx', '--show-sdk-path']).strip()]
        debug_identity = None
        for config in ('debug', 'release'):
            result = run(config + '-consumer', ['swift', 'run', '--package-path', PACKAGE, '-c', config, '--jobs', '2', 'JSONPathConsumer'])
            cases = verify_consumer(result)
            binary = Path(run(config + '-binpath', ['swift', 'build', '--package-path', PACKAGE, '-c', config, '--show-bin-path']).strip())
            modules = binary / 'Modules' if (binary / 'Modules').is_dir() else binary
            graphs = out / (config + '-graph')
            graphs.mkdir(exist_ok=True)
            for previous in graphs.glob('*.json'):
                previous.unlink()
            run(config + '-graph', ['swift', 'symbolgraph-extract', '-module-name', 'JSONPath', '-I', str(modules),
                '-target', target, *sdk, '-minimum-access-level', 'public', '-output-dir', str(graphs)])
            graph = graphs / 'JSONPath.symbols.json'
            graph_data = json.loads(graph.read_text())
            symbols = verify_graph(graph_data, require_locations=config == 'debug', reference=debug_identity)
            if config == 'debug':
                debug_identity = graph_identity(graph_data)
            for name, (source, diagnostic) in PROBES.items():
                file = out / (name + '.swift')
                file.write_text(source)
                run(config + '-' + name, ['swiftc', '-typecheck', '-swift-version', '6', '-package-name',
                    'jsonpath_external_probe', '-target', target, *sdk, '-I', str(modules), str(file)], diagnostic)
            receipt['configurations'][config] = dict(cases=cases, authored_symbols=symbols,
                graph_sha256=hashlib.sha256(graph.read_bytes()).hexdigest(), negative_probes=list(PROBES))
            save()
        receipt['status'] = 'passed'
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        receipt['error'] = str(error)
    save()
    if receipt['status'] != 'passed':
        print('JSONPATH_PUBLIC_API failed: ' + receipt['error'])
        return 1
    print(MARKER)
    return 0


if __name__ == '__main__':
    sys.exit(main())
