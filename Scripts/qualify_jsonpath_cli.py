#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Independent RFC 9535 CLI subprocess witnesses (exact bytes, exits, reports, staging)."""
import argparse
import hashlib
import json
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
CASE_IDS = ('occurrences', 'empty', 'escaped', 'filter', 'compile-before-open', 'malformed-tail',
            'duplicate-key', 'invalid-option', 'count-cap', 'atomic-install', 'atomic-tail', 'atomic-output-cap', 'transform-unchanged')
EXPECTED_EXITS = dict(zip(CASE_IDS, (0,0,0,0,3,5,5,2,6,0,5,6,0)))
MARKER = 'DXC05_JSONPATH_CLI passed cases=13'


def digest(data): return hashlib.sha256(data).hexdigest()


def check_receipt(data):
    return (data.get('status') == 'passed' and [r.get('id') for r in data.get('cases', [])] == list(CASE_IDS)
            and all(r.get('passed') is True and r.get('exit_code') == r.get('expected_exit') == EXPECTED_EXITS[r['id']] for r in data['cases']))


def execute(binary, output):
    output.mkdir(parents=True, exist_ok=False)
    receipt = {'schema_version':1, 'status':'failed', 'binary_sha256':digest(binary.read_bytes()), 'cases':[]}
    try:
        with tempfile.TemporaryDirectory(prefix='dxc05-cli-') as tmp:
            tmp = pathlib.Path(tmp)
            def run(name, args, stdin=b'', exit=0, expected=b'', extra=lambda p: True):
                p = subprocess.run([str(binary), *args], input=stdin, capture_output=True, timeout=30, cwd=tmp)
                (output/(name+'.stdin')).write_bytes(stdin)
                (output/(name+'.stdout')).write_bytes(p.stdout)
                (output/(name+'.stderr')).write_bytes(p.stderr)
                try: passed = p.returncode == exit and p.stdout == expected and bool(extra(p))
                except (ValueError, KeyError, OSError): passed = False
                receipt['cases'].append(dict(id=name, argv=args, exit_code=p.returncode, expected_exit=exit, passed=passed,
                                             stdin_sha256=digest(stdin), stdout_sha256=digest(p.stdout), stderr_sha256=digest(p.stderr)))
                if not passed: print(name, p.returncode, repr(p.stdout[:250]), repr(p.stderr[:250]), flush=True)
            def cap(**values):
                name='limits.json'; (tmp/name).write_text(json.dumps({'version':1,'cli':values})); return ['--limits-file',name]
            def report(p, count):
                r=json.loads(p.stderr)
                return r['completed'] is True and r['inputRecords']==1 and r['outputResults']==count and r['committedOutputResults']==count
            def record(path, value): return ('{"path":'+json.dumps(path, ensure_ascii=False)+',"value":'+value+'}\n').encode()
            data=b'[null,9007199254740993]'; expected=record('$[1]','9007199254740993')+record('$[0]','null')+record('$[1]','9007199254740993')
            run('occurrences',['jsonpath','$[1,0,1]','--report=json'],data,expected=expected,extra=lambda p:report(p,3))
            run('empty',['jsonpath','$[5]','--report=json'],b'[]',extra=lambda p:report(p,0))
            run('escaped',['jsonpath',"$['a/b~c']"],b'{"a/b~c":1}',expected=record("$['a/b~c']",'1'))
            run('filter',['jsonpath','$[?@ > 1]'],b'[0,2,1,3]',expected=record('$[1]','2')+record('$[3]','3'))
            run('compile-before-open',['jsonpath','$[','missing.json'],exit=3)
            run('malformed-tail',['jsonpath','$[*]'],b'[1] trailing',exit=5)
            run('duplicate-key',['jsonpath','$'],b'{"a":1,"\\u0061":2}',exit=5)
            run('invalid-option',['jsonpath','$','--raw-output'],b'null',exit=2)
            run('count-cap',['jsonpath','$[*]',*cap(totalResults=2)],b'[1,2,3]',exit=6)
            target=tmp/'target.ndjson'; target.write_bytes(b'prior')
            fileargs=['jsonpath','$[1,0,1]','--output',target.name,'--overwrite']
            run('atomic-install',fileargs,data,extra=lambda p:target.read_bytes()==expected)
            run('atomic-tail',fileargs,b'[1,2] tail',exit=5,extra=lambda p:target.read_bytes()==expected)
            run('atomic-output-cap',fileargs+cap(totalOutputBytes=40),data,exit=6,extra=lambda p:target.read_bytes()==expected and not list(tmp.glob('.swift-json-*.tmp')))
            run('transform-unchanged',['query','-c','.[]'],b'[1,null,1]',expected=b'1\nnull\n1\n')
        receipt['status']='passed' if [r['id'] for r in receipt['cases']]==list(CASE_IDS) and all(r['passed'] for r in receipt['cases']) else 'failed'
    except (OSError,ValueError,subprocess.SubprocessError) as e: receipt['error']=str(e)
    finally: (output/'receipt.json').write_text(json.dumps(receipt,indent=2,sort_keys=True)+'\n')
    if check_receipt(receipt): print(MARKER); return 0
    return 1


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__); p.add_argument('--binary',required=True); p.add_argument('--output',required=True); a=p.parse_args()
    raise SystemExit(execute((ROOT/a.binary).resolve(),(ROOT/a.output).resolve()))
