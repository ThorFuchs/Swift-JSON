#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the `swift-json` program for this machine and pack it for people without Swift.

The archive holds the program, the schema files it needs next to it, shell completions
and the licenses. On Linux the Swift runtime is linked in; build on the oldest system the
program should run on, because it needs at least that system's glibc.
"""
import argparse, gzip, hashlib, io, json, pathlib, platform, re, shutil, subprocess, tarfile, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
BUNDLE = 'Swift-JSON_JSONSchema.bundle'
COMPLETIONS = {'bash': 'share/bash-completion/completions/swift-json', 'zsh': 'share/zsh/site-functions/_swift-json',
               'fish': 'share/fish/vendor_completions.d/swift-json.fish'}
# The program's name in its macOS code signature.
IDENTIFIER = 'io.github.thorfuchs.swift-json'
# The newest glibc symbol version the Linux programs may need (RHEL 9, Ubuntu 22.04, Debian 12).
MAXIMUM_GLIBC = (2, 34)


def target():
    system = {'Darwin': 'macos', 'Linux': 'linux'}[platform.system()]
    return system, {'aarch64': 'arm64'}.get(platform.machine(), platform.machine())


def build(system, scratch):
    command = ['swift', 'build', '-c', 'release', '--product', 'swift-json', '--scratch-path', str(scratch)]
    if system == 'linux':
        command.append('--static-swift-stdlib')
    subprocess.run(command, cwd=ROOT, check=True)
    return pathlib.Path(subprocess.check_output([*command, '--show-bin-path'], cwd=ROOT, text=True).strip())


def glibc_needed(program):
    table = subprocess.check_output(['objdump', '-T', str(program)], text=True)
    return max(tuple(map(int, version.split('.'))) for version in re.findall(r'GLIBC_([0-9.]+)', table))


def stage(system, products, directory):
    """Lay out the archive and return facts about the program."""
    program = directory / 'bin/swift-json'
    program.parent.mkdir(parents=True)
    shutil.copy2(products / 'swift-json', program)
    subprocess.run(['strip', *(['-x'] if system == 'macos' else []), str(program)], check=True)
    facts = {}
    if system == 'macos':
        # strip invalidates the linker's ad hoc signature, without which arm64 refuses to run it.
        # The hardened runtime is what notarization requires, so the install test covers it.
        subprocess.run(['codesign', '--force', '--sign', '-', '--identifier', IDENTIFIER,
                        '--options', 'runtime', str(program)], check=True)
        facts['signature'] = 'ad hoc; Scripts/notarize_cli.py signs it for a release'
    else:
        glibc = glibc_needed(program)
        if glibc > MAXIMUM_GLIBC:
            raise SystemExit('The program needs glibc %d.%d; build it on an older system' % glibc)
        facts['glibc'] = '%d.%d' % glibc
    if str(ROOT).encode() in program.read_bytes():
        raise SystemExit('The program contains the path of this checkout')
    shutil.copytree(products / BUNDLE, program.parent / BUNDLE)
    for shell, name in COMPLETIONS.items():
        path = directory / name
        path.parent.mkdir(parents=True)
        path.write_bytes(subprocess.check_output([str(program), 'completions', shell]))
    for name in ('LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md'):
        shutil.copyfile(ROOT / name, directory / name)
    licenses = ['json-schema-spec-BSD-AFL.txt', 'regress-Apache-2.0.txt', 'Unicode-3.0.txt']
    if system == 'linux':
        licenses.append('ICU.txt')  # Linked in with Foundation.
    (directory / 'Licenses').mkdir()
    for name in licenses:
        shutil.copyfile(ROOT / 'Licenses' / name, directory / 'Licenses' / name)
    shutil.copytree(ROOT / 'Licenses/RhoeJSON', directory / 'Licenses/RhoeJSON')
    return facts


def archive(directory, destination):
    """The same files always give the same bytes: sorted, without times or owners."""
    with destination.open('wb') as stream, gzip.GzipFile(fileobj=stream, mode='wb', filename='', mtime=0, compresslevel=9) as zipped, \
            tarfile.open(fileobj=zipped, mode='w', format=tarfile.GNU_FORMAT) as tar:
        for path in sorted(directory.rglob('*')):
            if path.is_symlink():
                raise SystemExit('Unexpected link ' + str(path))
            if not path.is_file():
                continue
            data = path.read_bytes()
            entry = tarfile.TarInfo(directory.name + '/' + path.relative_to(directory).as_posix())
            entry.size, entry.mode = len(data), 0o755 if path.parent.name == 'bin' else 0o644
            tar.addfile(entry, io.BytesIO(data))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--output', type=pathlib.Path, default=ROOT / '.build/cli-programs')
    parser.add_argument('--scratch-path', type=pathlib.Path, default=ROOT / '.build/cli-program-build')
    arguments = parser.parse_args()
    system, architecture = target()
    arguments.output.mkdir(parents=True, exist_ok=True)
    products = build(system, arguments.scratch_path)
    with tempfile.TemporaryDirectory(prefix='swift-json-package-') as temporary:
        version = json.loads(subprocess.check_output([str(products / 'swift-json'), '--version', '--json']))
        name = 'swift-json-%s-%s-%s' % (version['version'], system, architecture)
        directory = pathlib.Path(temporary) / name
        facts = stage(system, products, directory)
        destination = arguments.output / (name + '.tar.gz')
        archive(directory, destination)
    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    (arguments.output / (name + '.tar.gz.sha256')).write_text(digest + '  ' + destination.name + '\n')
    print(json.dumps({'archive': destination.name, 'sha256': digest, 'bytes': destination.stat().st_size,
                      'revision': version['revision'], **facts}, indent=2))


if __name__ == '__main__':
    main()
