#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the real CLI subprocess, exact bytes, exits, stderr and atomic files."""
import argparse, hashlib, json, os, pathlib, re, signal, subprocess, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(); parser.add_argument('--binary', required=True); parser.add_argument('--output', required=True)
    args = parser.parse_args(); binary = (ROOT / args.binary).resolve(); rows = []
    def run(name, argv, data=b'', exit=0, expected=None, check=None, cwd=None):
        command = [str(binary), *argv]; process = subprocess.run(command, input=data, capture_output=True, timeout=30, cwd=cwd)
        ok = process.returncode == exit and (expected is None or process.stdout == expected)
        if check: ok = ok and check(process)
        rows.append({'id': name, 'command': ['swift-json', *[a if isinstance(a,str) else {'bytes_hex':a.hex()} for a in argv]], 'exit_code': process.returncode, 'expected_exit': exit,
                     'stdout_sha256': hashlib.sha256(process.stdout).hexdigest(), 'stdout_bytes': len(process.stdout),
                     'stderr_sha256': hashlib.sha256(process.stderr).hexdigest(), 'stderr_bytes': len(process.stderr), 'status': 'passed' if ok else 'failed'})
        if not ok: print(name, process.returncode, repr(process.stdout[:250]), repr(process.stderr[:500]), flush=True)
        return process
    with tempfile.TemporaryDirectory(prefix='swift-json-cli-') as temp:
        temp = pathlib.Path(temp)
        def file(name, data):
            path = temp / name; path.write_bytes(data); return str(path)
        def limit(**caps): return file('limits.json', json.dumps({'version':1,'cli':caps}).encode())
        run('help', ['--help'], check=lambda p: b'format' in p.stdout and not p.stderr)
        run('invalid-argv-utf8', ['format', b'\xff'], exit=2, expected=b'', check=lambda p: b'invalidArgvUTF8' in p.stderr)
        version = re.search(r'value = "([^"]+)"', (ROOT / 'Sources/JSONCLIEngine/CLIReleaseVersion.swift').read_text()).group(1)
        from generate_cli_identity import rendered
        revision = re.search(r'revision = "([^"]+)"', rendered()).group(1)
        run('version', ['--version'], expected=('swift-json ' + version + '\n').encode(), cwd=temp)
        run('version-json', ['--version','--json'], check=lambda p: json.loads(p.stdout)['version'] == version and json.loads(p.stdout)['revision'] == revision and json.loads(p.stdout)['revisionKind'] == 'source-sha256', cwd=temp)
        run('capabilities', ['capabilities','--json'], check=lambda p: json.loads(p.stdout)['version'] == 1 and json.loads(p.stdout)['executable']['revision'] == revision and not p.stderr, cwd=temp)
        script = run('completions-bash', ['completions','bash'], check=lambda p: p.stdout and not p.stderr, cwd=temp).stdout
        (temp / 'complete.bash').write_bytes(script)
        # The script itself, in the host's bash (3.2 on macOS): command, option, value, form and file.
        probe = """source ./complete.bash || exit 1
        t() { COMP_WORDS=("$@"); COMP_CWORD=$(($# - 1)); _swift_json; echo "${COMPREPLY[*]}"; }
        t swift-json st; t swift-json render --the; t swift-json render --theme = d; t swift-json query --arg a stream --slurpf
        t swift-json stream --limits offline ''; t swift-json schema provider ''; t swift-json validate --schema ''"""
        completed = subprocess.run(['bash', '--noprofile', '--norc', '-c', probe], capture_output=True, timeout=30, cwd=temp)
        rows.append({'id': 'completions-bash-answers', 'command': ['bash', '-c', 'source complete.bash; …'], 'exit_code': completed.returncode, 'expected_exit': 0,
                     'status': 'passed' if completed.stdout == b'stream\n--theme\ndark\n--slurpfile\ncheck cat array\nopenai-format openai-tool anthropic-format anthropic-tool gemini-format mcp-tool\n\n' and not completed.stderr else 'failed'})
        if rows[-1]['status'] == 'failed': print('completions-bash-answers', completed, flush=True)
        run('missing-command', [], exit=2, expected=b'')
        run('unknown-option', ['format','--unknown'], exit=2, expected=b'')
        run('usage-json-diagnostic', ['format','--diagnostics=json','--unknown'], exit=2, expected=b'', check=lambda p: json.loads(p.stderr)['kind'] == 'diagnostic' and json.loads(p.stderr)['category'] == 'usage')
        run('duplicate-option', ['format','--compact','--compact'], exit=2, expected=b'')
        run('indent-conflict', ['format','--compact','--tab'], exit=2, expected=b'')
        run('preserved-numbers', ['format','--compact'], b'[9007199254740993,0.10,-0,1e1000]', expected=b'[9007199254740993,0.10,-0,1e1000]\n')
        run('normalized-numbers', ['format','--compact','--number-style=normalized'], b'[0.10,-0]', expected=b'[0.1,0]\n')
        run('tab-indentation', ['format','--tab'], b'{"a":[1]}', expected=b'{\n\t"a": [\n\t\t1\n\t]\n}\n')
        scalar = '{"é":1,"é":2}'.encode()
        run('scalar-distinct-keys', ['format','-cS'], scalar, expected='{"é":2,"é":1}\n'.encode())
        run('duplicate-decoded-key', ['format','--compact'], b'{"a":1,"\\u0061":2}', exit=5, expected=b'')
        run('malformed-utf8', ['format'], b'"\xff"', exit=5, expected=b'')
        run('trailing-root', ['format'], b'{} []', exit=5, expected=b'')
        run('validation-syntax', ['validate'], b'{}', check=lambda p: json.loads(p.stdout) == {'valid':True,'issues':[],'truncated':False})
        run('validation-malformed', ['validate'], b'{', exit=5, expected=b'')
        schema = file('schema.json', b'{"type":"integer","minimum":3}')
        run('schema-valid', ['validate','--schema',schema], b'4', check=lambda p: json.loads(p.stdout)['valid'] is True)
        run('schema-invalid', ['validate','--schema',schema], b'2', exit=1, check=lambda p: json.loads(p.stdout)['valid'] is False and len(json.loads(p.stdout)['issues']) > 0)
        run('schema-bounded-issues', ['validate','--schema',schema,'--max-issues','0'], b'2', exit=1, check=lambda p: json.loads(p.stdout) == {'valid':False,'issues':[],'truncated':True})
        run('pointer-null', ['pointer','/a'], b'{"a":null}', expected=b'null\n')
        run('pointer-missing', ['pointer','/a'], b'{}', exit=5, expected=b'')
        run('pointer-allow-missing', ['pointer','/a','--allow-missing'], b'{}', exit=4, expected=b'')
        run('pointer-array-absence', ['pointer','/0','--allow-missing'], b'[]', exit=4, expected=b'')
        run('pointer-malformed-index-stays-error', ['pointer','/01','--allow-missing'], b'[]', exit=5, expected=b'')
        run('pointer-wrong-type', ['pointer','/a','--allow-missing'], b'[]', exit=5, expected=b'')
        run('pointer-escaped-key', ['pointer','/a~1b~0c'], b'{"a/b~c":1}', expected=b'1\n')
        patch = file('patch.json', b'[{"op":"remove","path":""}]')
        run('patch-root-absence', ['patch','--patch',patch], b'null', expected=b'')
        patch = file('patch.json', b'[{"op":"add","path":"/b","value":9007199254740993}]')
        run('patch-exact-value', ['patch','--patch',patch], b'{"a":1}', check=lambda p: b'9007199254740993' in p.stdout)
        patch = file('patch.json', b'[{"op":"add","path":"/b","value":2},{"op":"test","path":"/a","value":0}]')
        run('patch-failure-no-candidate', ['patch','--patch',patch], b'{"a":1}', exit=5, expected=b'')
        after = file('after.json', b'[{"id":2,"n":1.50},{"id":1}]')
        run('diff-position', ['diff','-',after], b'[{"id":2,"n":1},{"id":1}]', check=lambda p: json.loads(p.stdout) == [{'op':'replace','path':'/0/n','value':1.5}] and b'1.50' in p.stdout)
        run('diff-match-key-moves', ['diff','--match-key','id','-',after], b'[{"id":1},{"id":2,"n":1.5}]', check=lambda p: [x['op'] for x in json.loads(p.stdout)] == ['move'])
        run('diff-equal', ['diff','-',after], b'[{"n":1.5,"id":2},{"id":1}]', expected=b'[]\n')
        run('diff-check-equal', ['diff','--check','-',after], b'[{"n":1.5,"id":2},{"id":1}]', expected=b'[]\n')
        run('diff-check-different', ['diff','--check','-',after], b'[{"id":2},{"id":1}]', exit=1, check=lambda p: [x['op'] for x in json.loads(p.stdout)] == ['add'] and p.stderr == b'')
        patch = file('merge.json', b'{"a":null,"b":{"c":9007199254740993}}')
        run('patch-merge', ['patch','--merge','--patch',patch], b'{"a":1,"b":{"d":2.50}}', check=lambda p: json.loads(p.stdout) == {'b':{'d':2.5,'c':9007199254740993}} and b'2.50' in p.stdout)
        after = file('after.json', b'{"b":null}')
        run('diff-merge-null-refused', ['diff','--merge','-',after], b'{"a":1}', exit=5, expected=b'', check=lambda p: b'unrepresentableNull' in p.stderr)
        run('diff-merge', ['diff','--merge','-',after], b'{"a":1,"b":null}', check=lambda p: json.loads(p.stdout) == {'a':None})
        run('diff-arity', ['diff',after], exit=2, expected=b'')
        run('diff-option-conflict', ['diff','--merge','--match-key','id','-',after], exit=2, expected=b'')
        run('inspect-shape-prefix', ['inspect','shape','--at','/r','--max-rows','2'], b'{"r":[{"a":1},{"b":null},3]}', check=lambda p: (lambda r: r['version'] == 1 and r['coverage'] == {'complete':False,'examinedRows':2,'totalRows':3} and [(c['name'],c['missing'],c['null']) for c in r['columns']] == [('a',1,0),('b',1,1)])(json.loads(p.stdout)))
        run('inspect-structure', ['inspect','structure','--max-depth','1'], b'{"a/b":[1]}', check=lambda p: (lambda r: [(n['path'],n['kind'],n['children']) for n in r['nodes']] == [('','object',1),('/a~1b','array',1)] and r['coverage']['unexpandedNodes'] == 1)(json.loads(p.stdout)))
        run('inspect-shape-not-array', ['inspect','shape'], b'{}', exit=5, expected=b'', check=lambda p: b'wrongKind' in p.stderr)
        run('inspect-foreign-option', ['inspect','structure','--max-rows','1'], b'[]', exit=2, expected=b'')
        run('stream-number-style', ['stream','array','--number-style','preserved'], b'[2.50,1E3,100]', expected=b'2.50\n1E3\n100\n')
        run('stream-number-default', ['stream','cat'], b'2.50 1E3 100', expected=b'2.5\n1000\n100\n')
        run('i-json-accepts', ['format','--compact','--i-json'], b'[0.10,9007199254740991]', expected=b'[0.10,9007199254740991]\n')
        run('i-json-refuses', ['validate','--i-json'], b'[9007199254740993]', exit=5, expected=b'', check=lambda p: b'numberBeyondBinary64' in p.stderr)
        run('schema-infer-records', ['schema','infer','--strict'], b'{"a":1,"b":null}\n{"a":2.0}', check=lambda p: json.loads(p.stdout) == {'$schema':'https://json-schema.org/draft/2020-12/schema','type':'object','properties':{'a':{'type':'number'},'b':{'type':'null'}},'required':['a'],'additionalProperties':False})
        run('schema-infer-incomplete-input', ['schema','infer'], b'{"a":1}\n{', exit=5, expected=b'')
        run('schema-example', ['schema','example','-c'], b'{"type":"object","properties":{"id":{"type":"integer","minimum":5}},"required":["id"]}', expected=b'{"id":5}\n')
        run('schema-example-unsatisfiable', ['schema','example'], b'false', exit=5, expected=b'', check=lambda p: b'schemaExample.unsatisfiable' in p.stderr)
        run('schema-example-exhausted', ['schema','example','--max-attempts','3'], b'{"type":"string","pattern":"^(a|b)+c$"}', exit=6, expected=b'', check=lambda p: b'schemaExample.searchExhausted' in p.stderr)
        run('schema-provider-anthropic', ['schema','provider','anthropic-format','-'], b'{"type":"object","additionalProperties":false}', expected=b'{"type":"json_schema","schema":{"type":"object","additionalProperties":false}}\n')
        run('schema-provider-unenforced', ['schema','provider','gemini-format','-'], b'{"type":"string","minLength":1}', exit=1, check=lambda p: [i['code'] for i in json.loads(p.stdout)['issues']] == ['unenforcedKeyword'])
        run('types-from-data', ['types','--root-name','User'], b'{"id":1}\n{"id":2,"first_name":"a"}', check=lambda p: b'struct User: Codable' in p.stdout and b'case firstName = "first_name"' in p.stdout)
        run('types-from-schema', ['types','--from-schema','--public'], b'{"type":"array","items":{"type":"integer"}}', check=lambda p: p.stdout.endswith(b'public typealias Root = [Int]\n'))
        run('types-invalid-name', ['types','--root-name','class'], b'{}', exit=2, expected=b'')
        run('schema-infer-foreign-option', ['schema','infer','--name','x'], b'{}', exit=2, expected=b'')
        run('html-invalid-title-is-usage', ['render','--title','\x01'], b'{}', exit=2, expected=b'')
        run('static-html', ['render'], b'{"x":"<script>"}', check=lambda p: b'<!doctype html>' in p.stdout and b'<script>' not in p.stdout and b'script-src \'none\'' in p.stdout)
        run('interactive-explicit', ['render','--presentation','interactive'], b'[1]', check=lambda p: b'<script' in p.stdout and b'<details' in p.stdout)
        run('markdown-tabs', ['render','--format','markdown'], b'{"a":1}', expected=b'```json\n{\n\t"a": 1\n}\n```\n')
        run('render-text-tabs', ['render','--format','text'], b'{"a":1}', expected=b'{\n\t"a": 1\n}\n')
        run('unqualified-format-not-advertised', ['render','--format','pdf'], b'{}', exit=2, expected=b'')
        report = run('stderr-report', ['format','--compact','--diagnostics=json','--report=json'], b'null', expected=b'null\n', check=lambda p: json.loads(p.stderr)['completed'] is True and len(json.loads(p.stderr)['resolvedLimits']['cli']) == 16 and len(json.loads(p.stderr)['resolvedLimits']['json']) == 49)
        run('terminal-report', ['format','--diagnostics=json','--report=json'], b'{', exit=5, expected=b'', check=lambda p: len(p.stderr.splitlines()) == 2 and json.loads(p.stderr.splitlines()[1])['completed'] is False)
        run('zero-diagnostic-quota', ['format','--diagnostics=json','--report=json','--limits-file',limit(diagnosticBytes=0)], b'{', exit=5, expected=b'', check=lambda p: p.stderr == b'')
        run('small-diagnostic-quota', ['format','--diagnostics=json','--report=json','--limits-file',limit(diagnosticBytes=128)], b'{', exit=5, expected=b'', check=lambda p: len(p.stderr) <= 128 and all(json.loads(line)['kind'] == 'diagnostic' for line in p.stderr.splitlines()))
        source = file('source.json', b'{"a":1}'); target = temp/'output.json'
        run('atomic-install', ['format','--compact',source,'--output',str(target)], expected=b'', check=lambda p: target.read_bytes() == b'{"a":1}\n')
        run('existing-output-rejected', ['format',source,'--output',str(target)], exit=7, expected=b'', check=lambda p: target.read_bytes() == b'{"a":1}\n')
        run('input-output-collision', ['format',source,'--output',source,'--overwrite'], exit=7, expected=b'', check=lambda p: pathlib.Path(source).read_bytes() == b'{"a":1}')
        symlink = temp/'link.json'; symlink.symlink_to(target)
        run('output-symlink-rejected', ['format',source,'--output',str(symlink),'--overwrite'], exit=7, expected=b'', check=lambda p: symlink.is_symlink())
        malformed = file('broken.json', b'{} x')
        run('atomic-malformed-keeps-destination', ['format',malformed,'--output',str(target),'--overwrite'], exit=5, expected=b'', check=lambda p: target.read_bytes() == b'{"a":1}\n' and not list(temp.glob('.swift-json-*.tmp')))
        run('output-budget', ['format','--compact','--limits-file',limit(totalOutputBytes=3)], b'null', exit=6, expected=b'')
        run('staging-budget', ['format',source,'--output',str(target),'--overwrite','--limits-file',limit(diskStagingBytes=1)], exit=6, expected=b'', check=lambda p: target.read_bytes() == b'{"a":1}\n')
        overflow = file('overflow.json', b'{"version":1,"cli":{"totalResults":100000000000000000000}}')
        run('overflow-limit-usage', ['format','--limits-file',overflow], b'null', exit=2, expected=b'')
        malformed_config = file('invalid-limits.json', b'{')
        run('malformed-limit-usage', ['format','--limits-file',malformed_config], b'null', exit=2, expected=b'')
        run('unknown-limit', ['format','--limits-file',limit(unknownQuota=1)], b'null', exit=2, expected=b'')
        process = subprocess.Popen([str(binary),'format','--diagnostics=json','--output',str(temp/'cancelled.json')], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        # The exclusive staging file proves execute() began after the signal source
        # was installed. Keep stdin open until the command exits: communicate()
        # would otherwise introduce a competing EOF and make the test nondeterministic.
        deadline = time.monotonic()+5
        while not list(temp.glob('.swift-json-*.tmp')) and process.poll() is None and time.monotonic()<deadline: time.sleep(.01)
        ready = bool(list(temp.glob('.swift-json-*.tmp')))
        process.send_signal(signal.SIGINT); process.wait(timeout=5)
        stdout, stderr = process.communicate(timeout=5)
        rows.append({'id':'sigint-blocked-stdin','exit_code':process.returncode,'expected_exit':130,'stdout_bytes':len(stdout),'stderr_bytes':len(stderr),'status':'passed' if ready and process.returncode == 130 and not stdout and not list(temp.glob('.swift-json-*.tmp')) else 'failed'})
        fifo = temp/'input.fifo'; os.mkfifo(fifo)
        process = subprocess.Popen([str(binary),'format',str(fifo),'--output',str(temp/'fifo-output.json')], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        deadline = time.monotonic()+5
        while not list(temp.glob('.swift-json-*.tmp')) and process.poll() is None and time.monotonic()<deadline: time.sleep(.01)
        ready = bool(list(temp.glob('.swift-json-*.tmp')))
        process.send_signal(signal.SIGINT); process.wait(timeout=5)
        stdout, stderr = process.communicate(timeout=5)
        rows.append({'id':'sigint-named-fifo-open','exit_code':process.returncode,'expected_exit':130,'stdout_bytes':len(stdout),'stderr_bytes':len(stderr),'status':'passed' if ready and process.returncode == 130 and not stdout and not list(temp.glob('.swift-json-*.tmp')) else 'failed'})

    report = {'schema_version':1,'scope':'C1 foundation subprocess acceptance', 'status':'passed' if all(x['status']=='passed' for x in rows) else 'failed', 'observed':len(rows),'passed':sum(x['status']=='passed' for x in rows),'failed':sum(x['status']=='failed' for x in rows), 'binary_sha256':hashlib.sha256(binary.read_bytes()).hexdigest(), 'cases':rows}
    output = ROOT/args.output; output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(report,indent=2)+'\n'); print(json.dumps({k:v for k,v in report.items() if k!='cases'}))
    return 0 if report['status']=='passed' else 1
if __name__=='__main__':raise SystemExit(main())
