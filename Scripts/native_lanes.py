#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Select the macOS lanes for one Native CI run.

Pull requests run the short `apple` lane (Apple toolchain build and tests plus
the Apple-only probes) and the `docs` lane when documentation inputs changed.
Everything the Linux workflow already executes on both architectures stays
there. Pushes to main and release branches, manual dispatches (also on a pull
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


def select(event, ref, base_ref, changed):
    """Return (scope, lanes) for a workflow event; changed is None when unknown."""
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
    if not base_sha:
        return None
    result = subprocess.run(['git', 'diff', '--name-only', base_sha, 'HEAD'],
                            capture_output=True, text=True)
    return result.stdout.splitlines() if result.returncode == 0 else None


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
