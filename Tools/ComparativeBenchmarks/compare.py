#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Print a cross-library Markdown table from a package-benchmark baseline.

Usage: python3 compare.py .benchmarkBaselines/JSONBenchmarks/<baseline>/results.json

Benchmarks are named "<operation>.<fixture>.<library>". Each row is one workload,
each column one library; cells show the p50 and the ratio to Swift-JSON.
Standard library only; reads HdrHistogram buckets stored by package-benchmark.
"""
import json
import sys

LIBRARIES = ['swiftjson', 'direct', 'foundation', 'yyjson', 'ikiga']
TITLES = {'swiftjson': 'Swift-JSON', 'direct': 'Swift-JSON direct', 'foundation': 'Foundation', 'yyjson': 'swift-yyjson', 'ikiga': 'IkigaJSON'}


def value_at_index(histogram, index):
    half_magnitude = histogram['subBucketHalfCountMagnitude']
    half_count = 1 << half_magnitude
    bucket = (index >> half_magnitude) - 1
    sub_bucket = (index & (half_count - 1)) + half_count
    if bucket < 0:
        sub_bucket -= half_count
        bucket = 0
    return sub_bucket << (bucket + histogram['unitMagnitude'])


def percentile(histogram, fraction):
    total = histogram['_totalCount']
    if total == 0:
        return None
    target = max(1, int(total * fraction + 0.5))
    seen = 0
    for index, count in enumerate(histogram['counts']):
        seen += count
        if seen >= target:
            return value_at_index(histogram, index)
    return histogram['maxValue']


def scaled(value, metric):
    if metric in ('wallClock', 'cpuTotal'):
        for unit, size in (('s', 1e9), ('ms', 1e6), ('µs', 1e3)):
            if value >= size:
                return f'{value / size:.3g} {unit}'
        return f'{value} ns'
    for unit, size in (('G', 1e9), ('M', 1e6), ('K', 1e3)):
        if value >= size:
            return f'{value / size:.3g}{unit}'
    return str(value)


def main(path):
    data = json.load(open(path))
    results = data['results']
    table = {}
    for key, measurements in zip(results[0::2], results[1::2]):
        operation, fixture, library = key['name'].rsplit('.', 2)[0].split('.')[0], key['name'].split('.')[1], key['name'].split('.')[2]
        for measurement in measurements:
            metric = next(iter(measurement['metric']))
            if metric == 'throughput':
                continue
            table.setdefault(metric, {}).setdefault((operation, fixture), {})[library] = percentile(measurement['statistics']['histogram'], 0.5)
    machine = data.get('machine', {})
    print(f"Baseline `{data.get('baselineName')}` on {machine.get('processors')}× {machine.get('processorType')}, "
          f"{machine.get('memory')} GB. p50 per operation; ratio = library / Swift-JSON (below 1 means faster than Swift-JSON). "
          "A dash means not measured: the library failed the exact round-trip check.\n")
    for metric in sorted(table):
        print(f'### {metric}\n')
        print('| Workload | ' + ' | '.join(TITLES[l] for l in LIBRARIES) + ' |')
        print('|---|' + '---:|' * len(LIBRARIES))
        for (operation, fixture), row in sorted(table[metric].items()):
            base = row.get('swiftjson')
            cells = []
            for library in LIBRARIES:
                value = row.get(library)
                if value is None:
                    cells.append('–')
                elif library == 'swiftjson' or not base:
                    cells.append(scaled(value, metric))
                else:
                    cells.append(f'{scaled(value, metric)} ({value / base:.2f}×)')
            print(f'| {operation} {fixture} | ' + ' | '.join(cells) + ' |')
        print()


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
