#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Independent external-package DX-C01/C02 targets: Debug/Release, exact marker and source custody."""
import argparse
import hashlib
import json
import pathlib
import subprocess
import tempfile
import time
from archive_candidate import files
from preflight import collect
from dxc_graph import require

ROOT=pathlib.Path(__file__).resolve().parents[1]
PACKAGE=ROOT/'Examples/DXCConsumer'
TARGETS={'DXCCore':'DXC Core PASS','DXCPath':'DXC Path PASS','DXCSchema':'DXC Schema PASS','DXCTransform':'DXC Transform PASS','DXCInspection':'DXC Inspection PASS','DXCNavigation':'DXC Navigation PASS','DXCHTML':'DXC HTML PASS','DXCExamples':'DXC Examples PASS'}


def digest(data): return hashlib.sha256(data).hexdigest()


def snapshot(): return {p.relative_to(ROOT).as_posix():digest(p.read_bytes()) for p in files(ROOT)}


def execute(output):
    output.mkdir(parents=True,exist_ok=False)
    receipt={'schema_version':1,'status':'HOLD','scope':'independent candidate path-dependency targets, native Debug/Release; not exact-tag qualification',
             'environment':collect(),'commands':[],'markers':[]}
    try:
        require(receipt['environment']['status']=='passed','Supported native compiler/SDK required')
        expected={'Package.swift'}|{'Sources/'+n+'/main.swift' for n in TARGETS}
        actual={p.relative_to(PACKAGE).as_posix() for p in PACKAGE.rglob('*.swift') if not any(k in p.relative_to(PACKAGE).parts for k in ('.build','.swiftpm'))}
        require(actual==expected,'Unexpected independent consumer source inventory')
        before=snapshot();receipt['source_files']=len(before);receipt['source_manifest_sha256']=digest(json.dumps(before,sort_keys=True).encode())
        (ROOT/'.build').mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='dxc-consumer-',dir=ROOT/'.build') as temp:
            scratch=pathlib.Path(temp)/'scratch'
            def run(name,args,timeout,marker=None):
                start=time.monotonic()
                r=subprocess.run(args,cwd=ROOT,capture_output=True,timeout=timeout)
                (output/(name+'.stdout')).write_bytes(r.stdout);(output/(name+'.stderr')).write_bytes(r.stderr)
                receipt['commands'].append({'name':name,'args':[str(a).replace(str(ROOT),'.') for a in args],'exit':r.returncode,'seconds':round(time.monotonic()-start,3),'stdout_sha256':digest(r.stdout),'stderr_sha256':digest(r.stderr)})
                require(r.returncode==0,name+' failed; inspect retained logs')
                if marker is not None:
                    require(r.stdout==marker.encode()+b'\n',name+' exact marker differs')
                    receipt['markers'].append({'name':name,'marker':marker,'sha256':digest(r.stdout)})
            for config in ('debug','release'):
                args=['--package-path',str(PACKAGE),'--scratch-path',str(scratch),'--configuration',config]
                run('build-'+config,['swift','build',*args],480)
                for name,marker in TARGETS.items(): run(config+'-'+name,['swift','run','--skip-build',*args,name],60,marker)
                require(snapshot()==before,'Public source inputs changed')
            names=[c+'-'+n for c in ('debug','release') for n in TARGETS]
            require([m['name'] for m in receipt['markers']]==names and len(receipt['commands'])==18,'Unexpected execution population')
        receipt.update(status='PASS_DXC_CONSUMERS',runtime_witnesses=16,source_inputs_unchanged=True)
    except (OSError,ValueError,KeyError,subprocess.SubprocessError) as error:
        receipt['error']=str(error)
    finally:
        (output/'receipt.json').write_text(json.dumps(receipt,indent=2,sort_keys=True)+'\n')
        print(json.dumps({k:v for k,v in receipt.items() if k not in ('environment','commands','markers')},indent=2))
    return 0 if receipt['status']=='PASS_DXC_CONSUMERS' else 1


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--output',required=True)
    raise SystemExit(execute(pathlib.Path(parser.parse_args().output).resolve()))
