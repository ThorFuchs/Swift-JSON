#!/usr/bin/env python3
"""Read-only exact-tag consumer qualification for released Swift-JSON 1.12.1.
Builds an independent remote-dependency package (40 unchanged canonical targets).
No repository, release, kit or documentation writes. Python >= 3.9.
"""
import argparse, datetime, hashlib, json, os, pathlib, re, shutil, subprocess, sys, tempfile, time, zipfile
from verify_public_release import verify as verify_public_assets

URL = 'https://github.com/ThorFuchs/Swift-JSON.git'
VERSION = '1.12.1'
TAG = 'ba543b96e772c64d12ef84ee27479c99e1d5bc67'
COMMIT = '1b3202a7f5c9adcaf21a8aa5c2303eacea5d01de'
TREE = '963a2a1da796b5ef8f035f764de7b8aca94a4ce5'
SOURCE_MAP = 'cd5acac6076dfcf898801e44e1307c3d63f739c479de072d6cdafa867fb041f2'
RECIPES = [{'group': 'DeveloperGuide', 'target': 'GuideExactReadWrite', 'marker': 'DX-A exact-read-write PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideExactReadWrite/main.swift', 'sha256': 'f8cf8f9f3811f13eaf6d383e27ea9165737c919c9e4023ba46659371a98e4f9a', 'products': ['JSON']}, {'group': 'DeveloperGuide', 'target': 'GuideNativeCodable', 'marker': 'DX-A native-codable PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideNativeCodable/main.swift', 'sha256': 'afa58de1ff998634d105aff4120c601a11d25401cd289d03d9dc9dfc7bb398e2', 'products': ['JSON']}, {'group': 'DeveloperGuide', 'target': 'GuidePointerAndScalars', 'marker': 'DX-A pointer-and-scalars PASS', 'path': 'Examples/DeveloperGuide/Sources/GuidePointerAndScalars/main.swift', 'sha256': '26914afd17d2ee6a8e6566a4cecaa86e33242d3a09abd44ab13afe80da91ca72', 'products': ['JSON']}, {'group': 'DeveloperGuide', 'target': 'GuideSchemaPlan', 'marker': 'DX-A schema-plan PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideSchemaPlan/main.swift', 'sha256': 'ed8aa25ae9f5531e7e2f4d65bbe785b9f1bd8dfd2ba7be3965709f0a1e6c05cf', 'products': ['JSON', 'JSONSchema']}, {'group': 'DeveloperGuide', 'target': 'GuideQueryOccurrences', 'marker': 'DX-A query-occurrences PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideQueryOccurrences/main.swift', 'sha256': 'bbacf090692d77fece90d257f56dbbf1c100327c22a9bcc7dc10384ebb152a65', 'products': ['JSON', 'JSONPath']}, {'group': 'DeveloperGuide', 'target': 'GuidePatchRoot', 'marker': 'DX-A patch-root PASS', 'path': 'Examples/DeveloperGuide/Sources/GuidePatchRoot/main.swift', 'sha256': 'df0252e54f51dfe07f431d744d9bb250f012883aee12177d59f1524504b37654', 'products': ['JSON', 'JSONPatch']}, {'group': 'DeveloperGuide', 'target': 'GuideNdjson', 'marker': 'DX-A ndjson PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideNdjson/main.swift', 'sha256': '3ff41a4e890f46876e91c048abc845ad1ea24db9d85ce0ef2de4a4a9ec0e6a59', 'products': ['JSON', 'JSONStreaming']}, {'group': 'DeveloperGuide', 'target': 'GuideRenderInspection', 'marker': 'DX-A render-inspection PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideRenderInspection/main.swift', 'sha256': '08685e0d1769c5364dc7107b480b0fda48344b04c12aadd9519e0022299fdecb', 'products': ['JSON', 'JSONHTML']}, {'group': 'DeveloperGuide', 'target': 'GuideTrustedValues', 'marker': 'DX-A trusted-values PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideTrustedValues/main.swift', 'sha256': 'de7bfb4059fa7cba472d7e458c887fdca4ede05c192786da1e9cf660f01d77e4', 'products': ['JSON', 'JSONValueDSL']}, {'group': 'DeveloperGuide', 'target': 'GuideTypedTraversal', 'marker': 'DX-A typed-traversal PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideTypedTraversal/main.swift', 'sha256': '70ac2e521ad7201d5655da0f616bf70b96d2610ec71da388fae0cd9ae79cfb58', 'products': ['JSON', 'JSONNavigation']}, {'group': 'DeveloperGuide', 'target': 'GuideTransformOutput', 'marker': 'DX-A transform-output PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideTransformOutput/main.swift', 'sha256': 'e2bb7b6a0dce6e824aa2eea1b7143dc01296a7667041a83cd6c1e0a73f657c28', 'products': ['JSON', 'JSONTransform']}, {'group': 'DeveloperGuide', 'target': 'GuideSchemaDetails', 'marker': 'DX-A schema-details PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideSchemaDetails/main.swift', 'sha256': '0f64418e5ddaf0c5d83c67a7d0482395dfb2a2695f381aade429a9d344484678', 'products': ['JSON', 'JSONSchema']}, {'group': 'DeveloperGuide', 'target': 'GuideCertifiedExample', 'marker': 'DX-A certified-example PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideCertifiedExample/main.swift', 'sha256': 'c745822aa7ab6943c8c3c56f41117d4620b46cfadd98fa2b7acdf0287581a543', 'products': ['JSON', 'JSONSchema', 'JSONSchemaExamples']}, {'group': 'DeveloperGuide', 'target': 'GuideTextSequences', 'marker': 'DX-A text-sequences PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideTextSequences/main.swift', 'sha256': 'cee6d1737738fd590a727418d55c682c033b3c6e2e9253b131b7f2c81c6fe87b', 'products': ['JSON', 'JSONStreaming']}, {'group': 'DeveloperGuide', 'target': 'GuideRootArrayCompletion', 'marker': 'DX-A root-array-completion PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideRootArrayCompletion/main.swift', 'sha256': '1bd47753e81992d5bba8786f08375e53a34bd44bf27cbc4fc03cfb91d17b57e3', 'products': ['JSON', 'JSONStreaming']}, {'group': 'DeveloperGuide', 'target': 'GuideExactBridge', 'marker': 'DX-A exact-bridge PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideExactBridge/main.swift', 'sha256': 'd1b785ef11c4626ada34c7d9b4b66b47b1aa05b54448cede6cda6769952f70f3', 'products': ['JSON', 'JSONBridges']}, {'group': 'DeveloperGuide', 'target': 'GuideAuthoredSchema', 'marker': 'DX-A authored-schema PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideAuthoredSchema/main.swift', 'sha256': '3725610855e004fdd4dc6b88fb97bbb81ca1ed59fc17f1b76d0274dd096d8373', 'products': ['JSON', 'JSONSchema', 'JSONSchemaDSL']}, {'group': 'DeveloperGuide', 'target': 'GuideInspectionBatch', 'marker': 'DX-A inspection-batch PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideInspectionBatch/main.swift', 'sha256': '4bc2253faa2f2018a4092340a8e4cbc06610c162ef6ff150fe960cd316a69685', 'products': ['JSON', 'JSONInspection']}, {'group': 'DeveloperGuide', 'target': 'GuideInspectionShape', 'marker': 'DX-A inspection-shape PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideInspectionShape/main.swift', 'sha256': 'cdbdce5c7cacf8ed994969688577c0af800d9cf8e29aa594ceba8ad69bfdb142', 'products': ['JSON', 'JSONInspection']}, {'group': 'DeveloperGuide', 'target': 'GuideInspectionProjection', 'marker': 'DX-A inspection-projection PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideInspectionProjection/main.swift', 'sha256': '6fd4989afd1129f7ccc55973c39cb6e203673f2c890d31b2be6e3b467f9e6966', 'products': ['JSON', 'JSONInspection']}, {'group': 'DeveloperGuide', 'target': 'GuideInspectionGraph', 'marker': 'DX-A inspection-graph PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideInspectionGraph/main.swift', 'sha256': '710b587589dc737e619686e05f6597568ac1e0be001115c4456fd8fc3838abcf', 'products': ['JSON', 'JSONInspection']}, {'group': 'DeveloperGuide', 'target': 'GuideInspectionStore', 'marker': 'DX-A inspection-store PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideInspectionStore/main.swift', 'sha256': 'a8879a55b595e00cf834c02cc3ba520c3e42203475bb7fbea727c6a18f0705f1', 'products': ['JSON', 'JSONInspection']}, {'group': 'DeveloperGuide', 'target': 'GuideRenderStatic', 'marker': 'DX-A render-static PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideRenderStatic/main.swift', 'sha256': '847e714e13772b90b876c70c2578d283f500186cd2e07cdadaa29cd4e17f73ad', 'products': ['JSON', 'JSONHTML']}, {'group': 'DeveloperGuide', 'target': 'GuideBoundedErrors', 'marker': 'DX-A bounded-errors PASS', 'path': 'Examples/DeveloperGuide/Sources/GuideBoundedErrors/main.swift', 'sha256': '9a5cca5f8de02ee468ab169b1ada5d3b636e428093fc91aeab89dd87428f575b', 'products': ['JSON']}, {'group': 'DXBConsumer', 'target': 'DXBCore', 'marker': 'DXB Core PASS', 'path': 'Examples/DXBConsumer/Sources/DXBCore/main.swift', 'sha256': '8e5de0601b58a9421f7cedda963057c176920a1d1c3f3df3ca551165492e1fd8', 'products': ['JSON']}, {'group': 'DXBConsumer', 'target': 'DXBSchema', 'marker': 'DXB Schema PASS', 'path': 'Examples/DXBConsumer/Sources/DXBSchema/main.swift', 'sha256': '5bba9ce0c91946f3644e6741e0712afe2eb23f283ddeddefa1d21035c36b0333', 'products': ['JSON', 'JSONSchema']}, {'group': 'DXBConsumer', 'target': 'DXBPath', 'marker': 'DXB Path PASS', 'path': 'Examples/DXBConsumer/Sources/DXBPath/main.swift', 'sha256': 'cf62853d8108fb8b1c948d16952380c3383807ee68d7e708a5c40b55922cb78c', 'products': ['JSON', 'JSONPath']}, {'group': 'DXBConsumer', 'target': 'DXBPatch', 'marker': 'DXB Patch PASS', 'path': 'Examples/DXBConsumer/Sources/DXBPatch/main.swift', 'sha256': '91bdd9900d5baf12629b390e17caaf8eac9f417d33b73e965bdb01292516224f', 'products': ['JSON', 'JSONPatch']}, {'group': 'DXCConsumer', 'target': 'DXCCore', 'marker': 'DXC Core PASS', 'path': 'Examples/DXCConsumer/Sources/DXCCore/main.swift', 'sha256': 'f72bcaf7d9bdf54fb6ddc9a555b7c3a7d20d1e7c8594f11fa626e74aef8a3c57', 'products': ['JSON']}, {'group': 'DXCConsumer', 'target': 'DXCPath', 'marker': 'DXC Path PASS', 'path': 'Examples/DXCConsumer/Sources/DXCPath/main.swift', 'sha256': 'aaaa80d902727b5cb8058d4b38d2608cdef2262f47504bccab9c912f43f29edd', 'products': ['JSON', 'JSONPath']}, {'group': 'DXCConsumer', 'target': 'DXCSchema', 'marker': 'DXC Schema PASS', 'path': 'Examples/DXCConsumer/Sources/DXCSchema/main.swift', 'sha256': 'cc7dc916501e1dcfdb89bf69ac8269e6cf7aae177ddd6c6f881dd93413a02e5f', 'products': ['JSON', 'JSONSchema']}, {'group': 'DXCConsumer', 'target': 'DXCTransform', 'marker': 'DXC Transform PASS', 'path': 'Examples/DXCConsumer/Sources/DXCTransform/main.swift', 'sha256': 'da45a8ef70121539fa11a8bc74ea0e7c9970df5ab4bc735a8aeb686fbf33cb9c', 'products': ['JSON', 'JSONTransform']}, {'group': 'DXCConsumer', 'target': 'DXCInspection', 'marker': 'DXC Inspection PASS', 'path': 'Examples/DXCConsumer/Sources/DXCInspection/main.swift', 'sha256': '345f81dbc5b4f5e4287fef1df3861d48c4a8f85f5584a61c936d866d3271ce91', 'products': ['JSON', 'JSONInspection']}, {'group': 'DXCConsumer', 'target': 'DXCNavigation', 'marker': 'DXC Navigation PASS', 'path': 'Examples/DXCConsumer/Sources/DXCNavigation/main.swift', 'sha256': '03617fc8b9dfad5bee9e9552234721e8ee97b7e8e2248adbaebe425a1c2bbbb2', 'products': ['JSON', 'JSONNavigation']}, {'group': 'DXCConsumer', 'target': 'DXCHTML', 'marker': 'DXC HTML PASS', 'path': 'Examples/DXCConsumer/Sources/DXCHTML/main.swift', 'sha256': 'a55277cfa29e210b5d3592593730023c40edd76590b62db48b46afac4819e3cb', 'products': ['JSON', 'JSONHTML']}, {'group': 'DXCConsumer', 'target': 'DXCExamples', 'marker': 'DXC Examples PASS', 'path': 'Examples/DXCConsumer/Sources/DXCExamples/main.swift', 'sha256': '92d50191ab6e49974130a86c9949a4c44aea155755ced72185754f6606c9154c', 'products': ['JSON', 'JSONSchemaExamples']}, {'group': 'DXC0305Consumer', 'target': 'DXCCompleteTransform', 'marker': 'DXC03 Transform PASS', 'path': 'Examples/DXC0305Consumer/Sources/DXCCompleteTransform/main.swift', 'sha256': '5604c55ea5bbd78ebe6fb9db6e85a1c5207846c26eded5c6b9f017824265e036', 'products': ['JSON', 'JSONTransform']}, {'group': 'DXC0305Consumer', 'target': 'DXCCompleteStreaming', 'marker': 'DXC03 Streaming PASS', 'path': 'Examples/DXC0305Consumer/Sources/DXCCompleteStreaming/main.swift', 'sha256': '823ae288d8dce8cb35f5228fb89b697715dacc4c4c1c7537161c24b50ebe76b5', 'products': ['JSON', 'JSONStreaming']}, {'group': 'DXC0305Consumer', 'target': 'DXCRenderingPresets', 'marker': 'DXC04 HTML PASS', 'path': 'Examples/DXC0305Consumer/Sources/DXCRenderingPresets/main.swift', 'sha256': '8d2ec9d00df5afa5d35771034e82578d8d9a5af503e1c182a561d96f61d4d2a2', 'products': ['JSON', 'JSONHTML']}, {'group': 'DXC0305Consumer', 'target': 'DXIQIntegration', 'marker': 'DXIQ integrated workflow PASS', 'path': 'Examples/DXC0305Consumer/Sources/DXIQIntegration/main.swift', 'sha256': 'bdfe97b6db3192212146f8cfe7c8df5b6278461451894dcd178642835934fd21', 'products': ['JSON', 'JSONPath', 'JSONPatch', 'JSONSchema', 'JSONTransform', 'JSONStreaming', 'JSONHTML']}]
PRODUCTS = {p for item in RECIPES for p in item['products']}

def sha(data): return hashlib.sha256(data).hexdigest()
def need(condition, message):
    if not condition: raise RuntimeError(message)
def utc(): return datetime.datetime.now(datetime.timezone.utc).isoformat()
def dump(path,obj): path.write_text(json.dumps(obj,indent=2,sort_keys=True)+'\n',encoding='utf-8')
def manifest():
    need(len(RECIPES)==len({r['target'] for r in RECIPES})==40 and len(PRODUCTS)==13,'fixed inventory')
    targets=[]
    for r in RECIPES:
        deps=', '.join(f'.product(name: "{p}", package: "swift-json")' for p in r['products'])
        targets.append(f'        .executableTarget(name: "{r["target"]}", dependencies: [{deps}])')
    return ('// swift-tools-version: 6.4\nimport PackageDescription\n'
        'let package = Package(\n    name: "ExactTagConsumer1121",\n    platforms: [.macOS(.v15)],\n'
        f'    dependencies: [.package(url: "{URL}", exact: "{VERSION}")],\n    targets: [\n'
        + ',\n'.join(targets) + '\n    ],\n    swiftLanguageModes: [.v6]\n)\n')

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=pathlib.Path,required=True,help='Outside-checkout run root')
    parser.add_argument('--return-dir',type=pathlib.Path,default=pathlib.Path.home()/'Downloads')
    parser.add_argument('--describe',action='store_true',help='Print fixed inventory/manifest only, no execution')
    args=parser.parse_args()
    if args.describe:
        print(json.dumps({'version':VERSION,'commit':COMMIT,'tree':TREE,'targets':RECIPES,'manifest':manifest()},indent=2));return 0
    root=args.root.expanduser().resolve()
    if str(root).startswith('/Volumes/Backup/'):
        need(pathlib.Path('/Volumes/Backup').is_mount(),'Backup volume not mounted')
    need(all(not (p/'.git').exists() for p in (root,*root.parents)),'consumer run must be outside any Git checkout')
    root.mkdir(parents=True,exist_ok=True)
    run=pathlib.Path(tempfile.mkdtemp(prefix='ExactTag-1121-',dir=root)); ev=run/'evidence';ev.mkdir();print('RUN='+str(run),flush=True)
    receipt={'schema_version':1,'status':'HOLD','scope':'published exact 1.12.1, 40 canonical targets in Debug and Release, 13 JSONPath CLI cases and numeric diagnostic; new kit recipes independently cover separated-scalar EOF and budget behavior; not full product requalification','version':VERSION,'tag_object':TAG,'commit':COMMIT,'tree':TREE,'source_map_sha256':SOURCE_MAP,'started_utc':utc(),'commands':[],'markers':[]}
    env=os.environ.copy();env['PYTHONDONTWRITEBYTECODE']='1';env['GIT_TERMINAL_PROMPT']='0'
    env.setdefault('DEVELOPER_DIR','/Applications/Xcode.app/Contents/Developer')
    # Keep git configuration isolated from local mirrors/URL rewrites for this public dependency.
    env['GIT_CONFIG_GLOBAL']='/dev/null';env['GIT_CONFIG_NOSYSTEM']='1'
    def save(): dump(ev/'receipt.json',receipt)
    def execute(label,cmd,cwd=run,timeout=900,allowed=(0,),stdin=b''):
        print(label,flush=True);start=time.monotonic();timed_out=False
        try:
            r=subprocess.run([str(x) for x in cmd],cwd=cwd,env=env,input=stdin,capture_output=True,timeout=timeout)
            rc,out,err=r.returncode,r.stdout,r.stderr
        except subprocess.TimeoutExpired as e:
            rc,out,err=124,e.stdout or b'',e.stderr or b'';timed_out=True
        except OSError as e:
            rc,out,err=127,b'',str(e).encode()
        for suffix,data in [('stdout',out),('stderr',err)]: (ev/(label+'.'+suffix)).write_bytes(data)
        (ev/(label+'.stdin')).write_bytes(stdin)
        receipt['commands'].append({'stdin_sha256':sha(stdin),'label':label,'command':[str(x) for x in cmd],'cwd':str(cwd),'exit':rc,'seconds':round(time.monotonic()-start,3),'timeout':timed_out,'stdout_sha256':sha(out),'stderr_sha256':sha(err)})
        save();need(rc in allowed and not timed_out,label+' failed; inspect retained logs');return out
    def verify_map(label,checkout):
        ids=execute(label+'-identity',['git','log','-1','--format=%H %T'],cwd=checkout).decode().strip()
        need(ids==COMMIT+' '+TREE,label+' commit/tree mismatch')
        paths=execute(label+'-tracked',['git','ls-files','-z'],cwd=checkout).decode().rstrip('\0').split('\0')
        need(len(paths)==len(set(paths))==1748,label+' source population')
        entries=[]
        for p in sorted(paths):
            target=checkout/p;need(target.is_file() and not target.is_symlink(),label+' nonregular '+p)
            entries.append({'path':p,'sha256':sha(target.read_bytes())})
        need(sha(json.dumps(entries,sort_keys=True).encode())==SOURCE_MAP,label+' actual source bytes mismatch')
        return entries
    try:
        need(sys.platform=='darwin' and pathlib.Path(env['DEVELOPER_DIR']).is_dir(),'supported macOS/Xcode directory required')
        swift=execute('swift-path',['xcrun','--find','swift']).decode().strip();need(pathlib.Path(swift).is_file(),'Swift missing')
        need(re.search(r'Apple Swift version 6\.4(?:\.|\s)',execute('swift-version',[swift,'--version']).decode()) is not None,'expected supported Apple Swift 6.4.x')
        public=verify_public_assets(run/'published-assets');dump(ev/'public-assets.json',public)
        need(public['status']=='PASS_PUBLIC_ASSETS','public release asset readback failed')
        shutil.copy2(run/'published-assets'/'SHA256SUMS',ev/'release-SHA256SUMS')
        source=run/'tag-source'
        execute('clone-tag',['git','clone','--branch',VERSION,'--depth','1','--single-branch',URL,source],timeout=300)
        need(execute('annotated-tag',['git','rev-parse','refs/tags/'+VERSION],cwd=source).decode().strip()==TAG,'annotated tag object mismatch')
        need(execute('tag-type',['git','cat-file','-t',TAG],cwd=source).decode().strip()=='tag','not annotated')
        entries=verify_map('tag-source',source);dump(ev/'source-map.json',entries)
        execute('native-preflight',[sys.executable,'-B',source/'Scripts/preflight.py','--output',ev/'preflight.json'],cwd=source)
        need(json.loads((ev/'preflight.json').read_text())['status']=='passed','native preflight')
        execute('cli-identity',[sys.executable,'-B','Scripts/generate_cli_identity.py','--check'],cwd=source)
        consumer=run/'Consumer';consumer.mkdir();(consumer/'Package.swift').write_text(manifest());shutil.copy2(consumer/'Package.swift',ev/'Package.swift')
        dump(ev/'inventory.json',RECIPES)
        for item in RECIPES:
            b=(source/item['path']).read_bytes();need(sha(b)==item['sha256'],'canonical consumer source mismatch: '+item['target'])
            target=consumer/'Sources'/item['target']/'main.swift';target.parent.mkdir(parents=True);target.write_bytes(b)
        scratch=run/'Scratch';flags=['--package-path',str(consumer),'--cache-path',str(run/'Cache'),'--config-path',str(run/'Config'),'--security-path',str(run/'Security'),'--scratch-path',str(scratch)]
        mirror=execute('effective-mirror',[swift,'package',*flags,'config','get-mirror','--original',URL],allowed=(1,));need(not mirror.strip(),'effective mirror unexpectedly found')
        execute('resolve',[swift,'package',*flags,'resolve'],timeout=600)
        resolved=json.loads((consumer/'Package.resolved').read_text());pins=resolved['pins'];need(len(pins)==1 and pins[0]['location']==URL and pins[0]['state']=={'revision':COMMIT,'version':VERSION},'exact dependency pin mismatch');shutil.copy2(consumer/'Package.resolved',ev/'Package.resolved')
        checkouts=list((scratch/'checkouts').iterdir());need(len(checkouts)==1 and checkouts[0].is_dir(),'resolved checkout population')
        checkout=checkouts[0];need(verify_map('resolved',checkout)==entries,'resolved source differs from tag');
        graph=json.loads(execute('resolved-package-inventory',[swift,'package','--package-path',str(checkout),'dump-package']));need(not graph['dependencies'] and {x['name'] for x in graph['products']}==PRODUCTS|{'swift-json'},'resolved product/dependency inventory')
        for config in ('debug','release'):
            execute('build-'+config,[swift,'build',*flags,'-c',config,'--jobs','2'],timeout=3600)
            for item in RECIPES:
                label=config+'-'+item['target'];out=execute(label,[swift,'run',*flags,'-c',config,'--skip-build',item['target']],timeout=120)
                need(out==(item['marker']+'\n').encode(),'canonical marker mismatch '+label)
                receipt['markers'].append({'label':label,'marker':item['marker'],'stdout_sha256':sha(out)});save()
            need(verify_map(config+'-resolved',checkout)==entries,'resolved source mutated during '+config)
        need(len(receipt['markers'])==80,'expected 80 witnesses')
        # Actual published CLI source; build in separate scratch, not the consumer or source tree.
        cli_flags=['--package-path',str(source),'--scratch-path',str(run/'CLI-Scratch'),'--cache-path',str(run/'CLI-Cache'),'--config-path',str(run/'CLI-Config'),'--security-path',str(run/'CLI-Security')]
        execute('cli-build',[swift,'build',*cli_flags,'-c','release','--product','swift-json','--jobs','2'],timeout=3600)
        bindir=pathlib.Path(execute('cli-bin-path',[swift,'build',*cli_flags,'-c','release','--show-bin-path']).decode().strip())
        binary=bindir/'swift-json';need(binary.is_file(),'missing built CLI')
        version=json.loads(execute('cli-version',[binary,'--version','--json']))
        need(version.get('version')==VERSION and version.get('revisionKind')=='source-sha256' and version.get('revision')=='sha256:688c069b979544c14881de3f563d4515beef86470fe9ce39f86db9810a5dc248','CLI version/source identity')
        execute('cli-jsonpath',[sys.executable,'-B',source/'Scripts/qualify_jsonpath_cli.py','--binary',binary,'--output',ev/'jsonpath-cli'],timeout=300)
        cases=json.loads((ev/'jsonpath-cli'/'receipt.json').read_text())
        need(cases['status']=='passed' and len(cases['cases'])==13 and all(c['passed'] for c in cases['cases']),'canonical 13-case jsonpath CLI scope')
        out=execute('cli-invalid-number',[binary,'format','--diagnostics=json'],allowed=(5,),stdin=b'{"a":01}')
        failure=json.loads((ev/'cli-invalid-number.stderr').read_bytes())
        need(out==b'' and failure.get('category')=='input' and failure.get('code')=='invalidNumber' and failure.get('byteOffset')==5 and failure.get('metric') is None,'published invalidNumber CLI diagnostic')
        receipt['cli']={'binary_sha256':sha(binary.read_bytes()),'version':version,'jsonpath_cases':13,'invalid_number_exit':5,'invalid_number_offset':5}
        need(verify_map('final-tag-source',source)==entries,'tag source mutated')
        receipt['status']='PASS_EXACT_TAG_CONSUMERS';receipt['runtime_witnesses']=80;receipt['libraries']=13
    except Exception as e:
        receipt['error']=str(e);print('HOLD: '+str(e),file=sys.stderr)
    finally:
        receipt['finished_utc']=utc();save()
        files=sorted(p for p in ev.rglob('*') if p.is_file());(ev/'SHA256SUMS').write_text(''.join(f'{sha(p.read_bytes())}  {p.relative_to(ev).as_posix()}\n' for p in files))
        downloads=args.return_dir.expanduser().resolve();downloads.mkdir(parents=True,exist_ok=True)
        stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ');out=downloads/f'Swift-JSON-1.12.1-ExactTag-Return-{stamp}-{run.name[-6:]}.zip'
        with zipfile.ZipFile(out,'x',compression=zipfile.ZIP_DEFLATED) as z:
            for p in sorted(ev.rglob('*')):
                if p.is_file():z.write(p,p.relative_to(ev).as_posix())
        sidecar=out.with_suffix('.zip.sha256');sidecar.write_text(f'{sha(out.read_bytes())}  {out.name}\n')
        print('RETURN='+str(out));print('SHA256='+str(sidecar));print(receipt['status'])
    return 0 if receipt['status']=='PASS_EXACT_TAG_CONSUMERS' else 1

if __name__=='__main__': raise SystemExit(main())
