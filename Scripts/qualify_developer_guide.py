#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Run all source-bound developer examples in Debug and Release, on the supported host."""
import argparse
import hashlib
import json
import pathlib
import shutil
import subprocess
import tempfile
import time

from archive_candidate import files
from developer_guide import ROOT, EXAMPLES, check, require
from preflight import collect


def sha(data): return hashlib.sha256(data).hexdigest()


def snapshot():
    return {p.relative_to(ROOT).as_posix():sha(p.read_bytes()) for p in files(ROOT)}


def execute(output):
    output.mkdir(parents=True,exist_ok=False)
    receipt={'schema_version':1,'status':'HOLD','scope':'candidate path dependency, native Debug/Release, not published-tag qualification',
             'environment':collect(),'commands':[],'markers':[]}
    try:
        tasks=check()
        require(receipt['environment']['status']=='passed','Supported native compiler/SDK required')
        before=snapshot()
        receipt['source_manifest_sha256']=sha(json.dumps(before,sort_keys=True).encode())
        receipt['source_files']=len(before)
        package=ROOT/EXAMPLES
        (ROOT/'.build').mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='dx-a-guide-',dir=ROOT/'.build') as temp:
            scratch=pathlib.Path(temp)/'scratch'
            def run(name,args,timeout,expected=None):
                start=time.monotonic()
                r=subprocess.run(args,cwd=ROOT,capture_output=True,timeout=timeout)
                stdout=output/(name+'.stdout');stderr=output/(name+'.stderr')
                stdout.write_bytes(r.stdout);stderr.write_bytes(r.stderr)
                receipt['commands'].append({'name':name,'args':[str(a).replace(str(ROOT),'.') for a in args],
                    'exit':r.returncode,'seconds':round(time.monotonic()-start,3),
                    'stdout_sha256':sha(r.stdout),'stderr_sha256':sha(r.stderr)})
                require(r.returncode==0,name+' failed; inspect retained logs')
                if expected is not None:
                    require(r.stdout==expected.encode()+b'\n',name+' exact marker differs')
                    receipt['markers'].append({'name':name,'marker':expected,'sha256':sha(r.stdout)})
            for config in ('debug','release'):
                args=['--package-path',str(package),'--scratch-path',str(scratch),'--configuration',config]
                run('build-'+config,['swift','build',*args],480)
                for t in tasks:
                    run(config+'-'+t['id'],['swift','run','--skip-build',*args,t['target']],60,t['marker'])
                require(snapshot()==before,'Public source inputs changed during guide execution')
                check()
        expected_names=[c+'-'+t['id'] for c in ('debug','release') for t in tasks]
        require([m['name'] for m in receipt['markers']]==expected_names,'Missing/duplicate guide witnesses')
        for t in tasks:
            a,b=[m['sha256'] for m in receipt['markers'] if m['name'] in {'debug-'+t['id'],'release-'+t['id']}]
            require(a==b,'Debug/Release output differs: '+t['id'])
        receipt['tasks']=len(tasks);receipt['runtime_witnesses']=len(expected_names)
        receipt['source_inputs_unchanged']=True
        receipt['status']='PASS_DEVELOPER_GUIDE'
    except (OSError,ValueError,KeyError,subprocess.SubprocessError) as error:
        receipt['error']=str(error)
    finally:
        (output/'receipt.json').write_text(json.dumps(receipt,indent=2,sort_keys=True)+'\n')
        print(json.dumps({k:v for k,v in receipt.items() if k not in {'environment','commands','markers'}},indent=2))
    return 0 if receipt['status']=='PASS_DEVELOPER_GUIDE' else 1


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',required=True)
    args=parser.parse_args()
    raise SystemExit(execute(pathlib.Path(args.output).resolve()))
