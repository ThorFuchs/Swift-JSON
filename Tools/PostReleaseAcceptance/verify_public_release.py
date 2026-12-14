#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Anonymous exact 1.12.1 public asset verification; never changes a release."""
import argparse
import hashlib
import json
from pathlib import Path
import urllib.request
import urllib.parse

REPO = "ThorFuchs/Swift-JSON"
VERSION = "1.12.1"
COMMIT = "1b3202a7f5c9adcaf21a8aa5c2303eacea5d01de"
TAG = "ba543b96e772c64d12ef84ee27479c99e1d5bc67"
TREE = "963a2a1da796b5ef8f035f764de7b8aca94a4ce5"
RELEASE_ID = 479520317
PUBLISHED = "2026-12-12T14:24:59Z"
# Sealed identities from the pre-publication binary readback and subsequent remote metadata.
ASSETS = {
    "SHA256SUMS": (870332417, 402, "50c70cabd564a6771369b2bf03dc8c87305891949663a655b44d0714f0017ed8"),
    "Swift-JSON-1.12.1-DocC.MANIFEST.sha256": (870332410, 963623, "26103a46294fbf25d704b89623a7fb213e0dbdd051541c20a5b5dd1254c318c6"),
    "Swift-JSON-1.12.1-DocC.tar.gz": (870332412, 5831196, "f6d300263f9a71c41b113c47f35426c558698f0d80f68b614921c91f53ab5be3"),
    "Swift-JSON-1.12.1-qualification.json": (870332409, 6469, "a7cdc37705f9fc67e86c0090d375ef3c118e457e57e83f502ceb4833b43bda07"),
    "Swift-JSON-1.12.1-source.tar.gz": (870332413, 2621309, "9ee18a96c0e1c4c59692532c2a3733cc9cbed81e909ecae4f5bb02970d69a1e2"),
}


def require(value, message):
    if not value:
        raise ValueError(message)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def url(name):
    return f"https://github.com/{REPO}/releases/download/{VERSION}/{name}"


def read_public(url, maximum, accept):
    # No gh credentials, cookies, Authorization header or signed redirect URL in receipts.
    request = urllib.request.Request(url, headers={"User-Agent": "Swift-JSON-public-readback", "Accept": accept})
    with urllib.request.urlopen(request, timeout=120) as response:
        require(response.status == 200 and urllib.parse.urlsplit(response.url).scheme == "https", "public HTTPS readback failed")
        data = response.read(maximum + 1)
    require(len(data) <= maximum, "download exceeds sealed byte bound")
    return data


def validate_release(data):
    require(data.get("id") == RELEASE_ID and data.get("tag_name") == VERSION and data.get("published_at") == PUBLISHED
            and data.get("draft") is False and data.get("prerelease") is False, "unexpected published release identity")
    assets = data.get("assets", [])
    require(len(assets) == len(ASSETS) and {x["name"] for x in assets} == set(ASSETS), "asset population mismatch")
    for asset in assets:
        name = asset["name"]
        identity = (asset.get("id"), asset.get("size"), (asset.get("digest") or "").removeprefix("sha256:"))
        require(identity == ASSETS[name] and asset.get("state") == "uploaded" and asset.get("browser_download_url") == url(name), "asset metadata mismatch: " + name)


def check_manifest(data):
    found = {}
    for line in data.decode("ascii").splitlines():
        digest, name = line.split("  ", 1)
        require(name not in found, "duplicate release checksum")
        found[name] = digest
    require(found == {n: v[2] for n, v in ASSETS.items() if n != "SHA256SUMS"}, "release manifest differs from sealed identities")


def verify(output):
    output.mkdir(parents=True, exist_ok=False)
    report = {"status": "HOLD", "version": VERSION, "release_id": RELEASE_ID, "anonymous": True, "assets": []}
    try:
        for path in ("releases/latest", f"releases/tags/{VERSION}"):
            raw = read_public(f"https://api.github.com/repos/{REPO}/{path}", 2 * 1024 * 1024, "application/vnd.github+json")
            validate_release(json.loads(raw))
            (output / (path.replace("/", "-") + ".json")).write_bytes(raw)
        for name, (aid, size, digest) in sorted(ASSETS.items()):
            raw = read_public(url(name), size, "application/octet-stream")
            require(len(raw) == size and sha(raw) == digest, "asset byte identity mismatch: " + name)
            (output / name).write_bytes(raw)
            report["assets"].append({"name": name, "id": aid, "bytes": size, "sha256": digest})
        check_manifest((output / "SHA256SUMS").read_bytes())
        report["status"] = "PASS_PUBLIC_ASSETS"
    except Exception as e:
        report["error"] = str(e)
    finally:
        (output / "receipt.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--output", type=Path, required=True)
    a = p.parse_args()
    r = verify(a.output)
    print(json.dumps(r, indent=2))
    raise SystemExit(0 if r["status"] == "PASS_PUBLIC_ASSETS" else 1)
