#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Paired, informative Codable profile: PR base, pinned storage control, candidate.

Run from the existing comparative benchmark package. Do not feed these
profiles into the allocation-count gate: timing and sampled RSS are noisy.
"""
import json
import pathlib
import sys

from compare import percentile

FIXTURES = ("item", "items100", "feed500", "geo10k", "profileUnkeyed1000")
LABELS = ("base", "control", "candidate")
MODES = {"profile-memory": ("mallocBytesCount", "peakMemoryResidentDelta"),
         "profile-time": ("wallClock",)}


def measurements(path):
    results = json.loads(path.read_text())["results"]
    if len(results) % 2:
        raise ValueError(f"{path}: malformed result pairs")
    rows = {}
    for key, entries in zip(results[0::2], results[1::2]):
        for entry in entries:
            metric, = entry["metric"]
            histogram = entry["statistics"]["histogram"]
            pair = (key["name"], metric)
            if pair in rows or not histogram["_totalCount"]:
                raise ValueError(f"{path}: duplicate or empty {pair}")
            rows[pair] = (percentile(histogram, .5), percentile(histogram, .9), histogram["_totalCount"])
    return rows


def cell(value):
    p50, p90, n = value
    return f"{p50:,} / {p90:,} ({n})"


def main(root):
    print("## Paired Codable profile (informative, not the allocation gate)")
    print("Cells: p50 / p90 (sample count), raw requested bytes, sampled resident-byte delta, or ns.")
    print("Zero resident delta can mean sampling/allocator reuse; it is not proof of no memory use.\n")
    for mode, metrics in MODES.items():
        data = {label: measurements(root / f"{mode}-{label}" / "results.json") for label in LABELS}
        for metric in metrics:
            print(f"### {metric}")
            print("| Fixture | PR base | Pinned storage control | Candidate | Candidate/control p50 | Foundation (candidate host) |")
            print("|---|---:|---:|---:|---:|---:|")
            for fixture in FIXTURES:
                name = f"encode.{fixture}.swiftjson"
                values = [data[label][name, metric] for label in LABELS]
                foundation = data["candidate"][f"encode.{fixture}.foundation", metric]
                ratio = f"{values[2][0] / values[1][0]:.3f}x" if values[1][0] else "n/a"
                print("| " + " | ".join([fixture, *(cell(value) for value in values), ratio, cell(foundation)]) + " |")
            print()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: profile_codable.py BASELINES_DIRECTORY")
    try:
        main(pathlib.Path(sys.argv[1]))
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f"Incomplete diagnostic profile: {error}")
