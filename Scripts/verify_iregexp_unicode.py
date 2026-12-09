#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Independent RFC 9485 category interval audit against pinned Unicode 13 data.

Offline verification uses the canonical interval digest computed from the exact
DerivedGeneralCategory.txt pin. Supply that original file to replay the reference
extraction independently of the generated Swift table and its generator.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
CATEGORIES = tuple(sorted('L Ll Lm Lo Lt Lu M Mc Me Mn N Nd Nl No P Pc Pd Pe Pf Pi Po Ps Z Zl Zp Zs S Sc Sk Sm So C Cc Cf Cn Co'.split()))
INPUT_SHA256 = '4502f0969e4e6558c4b4c6ca4c23dad70b863d61dd3d5eed1a62a6c3c99fd570'
INPUT_BYTES = 259503
REFERENCE_SHA256 = '0de568b5fe0b15cf4e8b01cd2ae62498b7bc1da26c5e76b30abdfcfee7b4716f'


def scalar_intervals(ranges):
    selected = []
    for a, b in ranges:
        if not 0 <= a <= b <= 0x10ffff:
            raise ValueError('Invalid Unicode category interval')
        selected.extend((lo, hi) for lo, hi in ((a, min(b, 0xd7ff)), (max(a, 0xe000), b)) if lo <= hi)
    merged = []
    for a, b in sorted(selected):
        if merged and a <= merged[-1][1] + 1:
            merged[-1] = (merged[-1][0], max(merged[-1][1], b))
        else:
            merged.append((a, b))
    return merged


def from_ucd(data):
    if len(data) != INPUT_BYTES or hashlib.sha256(data).hexdigest() != INPUT_SHA256:
        raise ValueError('I-Regexp reference UCD byte identity changed')
    leaves = {}
    for line in data.decode('utf-8').splitlines():
        row = line.split('#', 1)[0].strip()
        if not row:
            continue
        points, category = (part.strip() for part in row.split(';'))
        ends = points.split('..')
        leaves.setdefault(category, []).append((int(ends[0], 16), int(ends[-1], 16)))
    return {category: scalar_intervals(pair for leaf, ranges in leaves.items()
            if leaf == category or len(category) == 1 and leaf.startswith(category) for pair in ranges)
            for category in CATEGORIES}


def from_swift(source):
    if 'package static let version = "13.0.0"' not in source:
        raise ValueError('I-Regexp Unicode version changed')
    aliases_text = source.split('private static let aliases: [(String, Int)] = [', 1)[1].split('    ]', 1)[0]
    pairs = re.findall(r'^\s*\("([^"]+)", (\d+)\),$', aliases_text, re.M)
    aliases = {name: int(index) for name, index in pairs}
    if len(aliases) != len(pairs):
        raise ValueError('Duplicate Unicode property alias')
    table_text = source.split('private static let tables: [[UInt32]] = [', 1)[1].split('    ]', 1)[0]
    rows = []
    for line in table_text.splitlines():
        if not line.strip():
            continue
        if not re.fullmatch(r'\s*\[(?:0x[0-9a-f]+(?:,0x[0-9a-f]+)*)?\],', line):
            raise ValueError('Unexpected generated table row')
        values = [int(value, 16) for value in re.findall(r'0x[0-9a-f]+', line)]
        if len(values) % 2:
            raise ValueError('Unpaired Unicode category endpoint')
        rows.append(list(zip(values[::2], values[1::2])))
    result = {}
    for category in CATEGORIES:
        ranges = rows[aliases[category]]
        if any(a <= previous[1] for previous, (a, _) in zip(ranges, ranges[1:])):
            raise ValueError('Unsorted or overlapping runtime category intervals')
        result[category] = scalar_intervals(ranges)
    return result


def canonical(categories):
    return ''.join(f'{category} {a:06x} {b:06x}\n' for category in CATEGORIES
                   for a, b in categories[category]).encode('ascii')


def verify(root=ROOT, ucd=None):
    provenance = json.loads((root / 'Documentation/Qualification/UnicodeProvenance.json').read_text())
    reference = next((row for row in provenance['inputs'] if row['path'] == 'extracted/DerivedGeneralCategory.txt'), None)
    if (provenance['unicode_version'] != '13.0.0' or reference is None or
        (reference['sha256'], reference['bytes']) != (INPUT_SHA256, INPUT_BYTES)):
        raise ValueError('I-Regexp Unicode provenance pin changed')
    source = (root / 'Sources/JSONRegexRuntime/RegexUnicodeTables.swift').read_text()
    runtime = from_swift(source)
    data = canonical(runtime)
    intervals = sum(len(ranges) for ranges in runtime.values())
    leaves = sum(b-a+1 for category, ranges in runtime.items() if len(category) == 2 for a, b in ranges)
    if (len(runtime), intervals, leaves, len(data), hashlib.sha256(data).hexdigest()) != (
            36, 6022, 1112064, 100227, REFERENCE_SHA256):
        raise ValueError('I-Regexp Unicode scalar membership differs from pinned reference')
    if ucd is not None:
        if from_ucd(ucd.read_bytes()) != runtime:
            raise ValueError('I-Regexp Unicode reference replay differs from runtime')
    return dict(status='passed', unicode_version='13.0.0', categories=36, intervals=intervals,
                scalar_domain=leaves, canonical_sha256=REFERENCE_SHA256,
                original_ucd_replayed=ucd is not None)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ucd', type=Path, help='Original pinned DerivedGeneralCategory.txt')
    print(json.dumps(verify(ucd=parser.parse_args().ucd), sort_keys=True))
