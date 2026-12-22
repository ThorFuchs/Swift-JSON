#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Select the macOS lanes for one Native CI run.

Ordinary pull requests run the short `apple` lane (Apple toolchain build and tests plus
the Apple-only probes) and the `docs` lane when documentation inputs changed.
Everything the Linux workflow already executes on both architectures stays
there. Pure documentation updates to main keep just the native docs lane.
Release branches, other pushes to main, manual dispatches (also on a pull
request branch) and pull requests into a release branch run the complete
six-lane qualification.
"""
import json, os, re, subprocess, sys

FULL = [('native', 90), ('archive', 90), ('safety', 60), ('docs', 60),
        ('composition', 60), ('platform-floor', 120)]
PULL_REQUEST = [('apple', 60)]
DOCS_INPUTS = re.compile(r'^(Sources/|Documentation/|Examples/|README\.md$|Package\.swift$'
                         r'|Scripts/(build_documentation|documentation_|serve_documentation|developer_guide|test_documentation)'
                         r'|\.github/workflows/native\.yml$)')


# Only authoring inputs. Scripts, examples, workflow edits and package inputs
# may affect execution beyond the docs lane and must keep the usual matrix.
DOCS_ONLY = re.compile(r'(?:README\.md|Documentation/(?:Site|Identity)/.+|Sources/[^/]+/Documentation\.docc/.+)')


def select(event, ref, base_ref, changed):
    """Return (scope, lanes) for a workflow event; changed is None when unknown."""
    main_update = ((event == 'pull_request' and base_ref == 'main') or
                   (event == 'push' and ref == 'refs/heads/main'))
    if main_update and changed and all(DOCS_ONLY.fullmatch(path) for path in changed):
        return 'documentation', [('docs', 60)]
    if event == 'pull_request' and not base_ref.startswith('release/'):
        lanes = list(PULL_REQUEST)
        if changed is None or any(DOCS_INPUTS.match(path) for path in changed):
            lanes.append(('docs', 60))
        return 'pull-request', lanes
    # Automatic main CI keeps the scoped archive witness; release work and
    # explicit dispatch replay the complete Git-free archive.
    scoped_archive = event == 'push' and ref == 'refs/heads/main'
    return 'full', [('archive-pr' if lane == 'archive' and scoped_archive else lane, limit)
                    for lane, limit in FULL]


def changed_files(base_sha):
    if not re.fullmatch('[0-9a-f]{40}', base_sha or ''):
        return None
    result = subprocess.run(['git', 'diff', '--name-only', '--no-renames', '-z', base_sha, 'HEAD'],
                            capture_output=True)
    # A move out of Sources must include the deleted path in the decision.
    return [os.fsdecode(p) for p in result.stdout.split(b'\0') if p] if result.returncode == 0 else None


def main():
    env = os.environ
    scope, lanes = select(env.get('EVENT_NAME', ''), env.get('GITHUB_REF', ''),
                          env.get('BASE_REF', ''), changed_files(env.get('BASE_SHA', '')))
    matrix = [{'lane': lane, 'timeout_minutes': limit} for lane, limit in lanes]
    print('scope=' + scope)
    print('lanes=' + json.dumps(matrix, separators=(',', ':')))
    print('Native CI scope ' + scope + ': ' + ', '.join(lane for lane, _ in lanes), file=sys.stderr)
    return 0


if __name__ == '__main__':
    sys.exit(main())
