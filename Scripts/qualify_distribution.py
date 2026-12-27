#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Public consumer with compiled-in meta-schemas; touch only owned build output."""
import argparse, hashlib, json, os, pathlib, re, shutil, subprocess, time
ROOT = pathlib.Path(__file__).resolve().parents[1]

def main():
    p = argparse.ArgumentParser(); p.add_argument('--output', required=True); a = p.parse_args()
    output = ROOT / a.output; output.mkdir(parents=True, exist_ok=True)
    receipt = dict(status='failed', commands=[], resource_probes=2)
    environment = os.environ.copy()
    for key in ('PACKAGE_RESOURCE_BUNDLE_PATH', 'PACKAGE_RESOURCE_BUNDLE_URL'):
        environment.pop(key, None)
    def save(): (output/'distribution.json').write_text(json.dumps(receipt,indent=2)+'\n')
    save()
    def run(name, command, expected=None):
        start = time.monotonic(); log = output / (name+'.log')
        with log.open('w') as stream:
            result = subprocess.run(command, cwd=ROOT, env=environment, stdout=stream, stderr=subprocess.STDOUT, timeout=1800)
        text = log.read_text()
        receipt['commands'].append(dict(command=command, exit_code=result.returncode, seconds=time.monotonic()-start,
            log=log.name, sha256=hashlib.sha256(log.read_bytes()).hexdigest()))
        save()
        assert result.returncode == 0 and (expected is None or expected in text), name
        return text.strip()
    package = 'Tools/DistributionAcceptance'
    # The native backend loads tests from a nested .xctest image under a helper;
    # the compiled-in meta-schemas must load there as in a standalone executable.
    for configuration in ('debug', 'release'):
        text = run('native-test-host-' + configuration,
            ['swift', 'test', '-c', configuration, '--build-system', 'native',
             '--package-path', package, '--scratch-path', str(output / 'native-test-host')],
            'DISTRIBUTION native_test_host nine_offline_resources exact_verdicts')
        assert re.findall(r'Test run with (\d+) tests? in[^\n]*passed', text) == ['1'], 'Native host discovery changed'
    receipt['native_test_host'] = dict(configurations=['debug', 'release'], functions=1,
        backend='native', resource_overrides_used=False)
    save()
    run('build', ['swift','build','-c','release','--package-path',package])
    directory = pathlib.Path(run('bin-path', ['swift','build','-c','release','--package-path',package,'--show-bin-path']))
    executable = directory / 'DistributionAcceptance'
    # The meta-schemas are compiled in (ADR 0025): no resource bundle is installed,
    # and a copy of the executable alone in another directory still loads all nine.
    bundles = list(directory.glob('Swift-JSON_JSONSchema.*'))
    receipt['observed_layout'] = dict(schema_bundles=[q.name for q in bundles])
    save()
    assert not bundles, 'Unexpected installed schema bundle'
    receipt['executable_sha256'] = hashlib.sha256(executable.read_bytes()).hexdigest()
    run('intact', [str(executable),'intact'], 'DISTRIBUTION intact nine_offline_resources')
    alone = output / 'self-contained'
    shutil.rmtree(alone, ignore_errors=True); alone.mkdir()
    shutil.copy2(executable, alone / executable.name)
    run('self-contained', [str(alone / executable.name),'intact'], 'DISTRIBUTION intact nine_offline_resources')
    shutil.rmtree(alone)
    receipt.update(status='passed')
    (output/'distribution.json').write_text(json.dumps(receipt,indent=2)+'\n')

if __name__ == '__main__': main()
