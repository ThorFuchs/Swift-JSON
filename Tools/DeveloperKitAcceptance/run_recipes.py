#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Copy canonical recipes to a NEW outside-checkout directory and run SwiftPM.

Writes: source copy, isolated cache/config/security/scratch, logs, receipt.json.
Resolves public HTTPS exact 1.12.1 (the kit's pinned library version). No installation or personal settings edits.
Use the supported Swift toolchain in PATH/DEVELOPER_DIR before invoking.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Scripts"))
from validate_developer_kit import LIBRARY_VERSION, PRODUCTS, RECIPES, CHECK_IDS, STABLE, TREE, files, require, sha, validate_plugin

SOURCE_MAP_SHA256 = "cd5acac6076dfcf898801e44e1307c3d63f739c479de072d6cdafa867fb041f2"

def exact_checks(text):
    checks = [line for line in text.splitlines() if line.startswith("KIT_CHECK ")]
    summary = "KIT_RECIPES passed recipes=%d libraries=%d" % (len(RECIPES), len(PRODUCTS))
    require(checks == ["KIT_CHECK " + name + " passed" for name in CHECK_IDS] and text.splitlines().count(summary) == 1,
            "exact recipe assertion identity/completion mismatch")
    return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    require(not output.exists(), "output must not exist")
    # Refuse ANY Git parent, including a linked checkout or unrelated consumer repo.
    for parent in (output, *output.parents):
        require(not (parent / ".git").exists(), "consumer must be outside every checkout")
    plugin = ROOT / "plugins/swift-json"
    validate_plugin(plugin)
    env = os.environ.copy()
    env.update(GIT_TERMINAL_PROMPT="0", GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
    output.mkdir(parents=True)
    source = plugin / "skills/swift-json/assets/consumer"
    shutil.copytree(source, output / "Consumer")
    receipt = {"schema_version": 1, "status": "running", "commands": [], "environment": {
        key: os.environ[key] for key in ("DEVELOPER_DIR", "SDKROOT") if key in os.environ},
        "source": {p: sha(b) for p, b in files(source).items()}}
    def save():
        (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    def run(label, command, allowed=(0,), cwd=output):
        started = time.time()
        try:
            result = subprocess.run(command, cwd=cwd, env=env, capture_output=True, timeout=3600)
        except subprocess.TimeoutExpired as e:
            result = subprocess.CompletedProcess(command, 124, e.stdout or b"", e.stderr or b"")
        except OSError as e:
            result = subprocess.CompletedProcess(command, 127, b"", str(e).encode())
        channels = []
        for suffix, data in [("stdout", result.stdout), ("stderr", result.stderr)]:
            path = output / (label + "." + suffix)
            path.write_bytes(data)
            channels.append({"path": path.name, "bytes": len(data), "sha256": sha(data)})
        receipt["commands"].append({"label": label, "command": command, "cwd": str(cwd),
            "started_unix": started, "duration_seconds": time.time() - started,
            "exit": result.returncode, "channels": channels})
        save()
        require(result.returncode in allowed, label + " failed; inspect retained logs")
        return result.stdout
    try:
        swift = run("swift-path", ["xcrun", "--find", "swift"]).decode().strip()
        require(Path(swift).is_file(), "missing selected Swift executable")
        run("swift-version", [swift, "--version"])
        run("native-preflight", [sys.executable, "-B", str(ROOT / "Scripts/preflight.py"),
            "--output", str(output / "preflight.json")], cwd=ROOT)
        flags = ["--package-path", str(output / "Consumer"), "--cache-path", str(output / "Cache"),
                 "--config-path", str(output / "Config"), "--security-path", str(output / "Security"),
                 "--scratch-path", str(output / "Scratch")]
        # The isolated config has no preexisting mirrors. Also query effective SwiftPM behavior.
        mirror = run("effective-mirror", [swift, "package", *flags, "config", "get-mirror", "--original",
            "https://github.com/ThorFuchs/Swift-JSON.git"], allowed=(1,))
        require(not mirror.strip(), "unexpected effective mirror")
        run("resolve", [swift, "package", *flags, "resolve"])
        resolved = json.loads((output / "Consumer/Package.resolved").read_text())
        pins = resolved["pins"]
        require(len(pins) == 1 and pins[0]["location"] == "https://github.com/ThorFuchs/Swift-JSON.git"
                and pins[0]["state"] == {"revision": STABLE, "version": LIBRARY_VERSION}, "resolved pin mismatch")
        checkouts = list((output / "Scratch/checkouts").iterdir())
        require(len(checkouts) == 1 and checkouts[0].is_dir(), "resolved checkout population mismatch")
        checkout = checkouts[0]
        identity = run("checkout-identity", ["git", "log", "-1", "--format=%H %T"], cwd=checkout).decode().strip()
        require(identity == STABLE + " " + TREE, "checkout identity mismatch")
        def verify_checkout(label):
            require(run(label + "-identity", ["git", "log", "-1", "--format=%H %T"], cwd=checkout).decode().strip() == STABLE + " " + TREE, "checkout identity changed")
            names = run(label + "-tracked", ["git", "ls-files", "-z"], cwd=checkout).decode().rstrip("\0").split("\0")
            require(len(names) == len(set(names)) == 1748, "exact released source population mismatch")
            entries = []
            for name in sorted(names):
                f = checkout / name
                require(f.is_file() and not f.is_symlink(), "nonregular source path: " + name)
                entries.append({"path": name, "sha256": sha(f.read_bytes())})
            require(sha(json.dumps(entries, sort_keys=True).encode()) == SOURCE_MAP_SHA256, "released source bytes differ")
            require(json.loads((output / "Consumer/Package.resolved").read_text()) == resolved, "resolved pin changed")
            return entries
        receipt["source_map_sha256"] = SOURCE_MAP_SHA256
        initial_sources = verify_checkout("before")
        (output / "source-map.json").write_text(json.dumps(initial_sources, indent=2) + "\n")
        compatibility = json.loads((plugin / "skills/swift-json/references/compatibility.json").read_text())
        for recipe in compatibility["recipes"]:
            for source_record in recipe["sources"]:
                require(sha((checkout / source_record["path"]).read_bytes()) == source_record["sha256"],
                    "tagged source-map hash mismatch: " + source_record["path"])
        receipt["recipe_source_bindings"] = sum(len(r["sources"]) for r in compatibility["recipes"])
        graph = json.loads(run("package-inventory", [swift, "package", "--package-path", str(checkout), "dump-package"]))
        require(not graph["dependencies"], "root graph is not empty")
        require({p["name"] for p in graph["products"]} == PRODUCTS | {"swift-json"}, "product inventory mismatch")
        run("tagged-cli-identity", ["python3", "-B", "Scripts/generate_cli_identity.py", "--check"], cwd=checkout)
        expected = None
        for configuration in ["debug", "release"]:
            text = run(configuration, [swift, "run", *flags, "-c", configuration, "Consumer"]).decode()
            checks = exact_checks(text)
            require(verify_checkout(configuration) == initial_sources, "source identity changed")
            if expected is not None:
                require(checks == expected, "Debug/Release witness mismatch")
            expected = checks
            receipt[configuration + "_checks"] = len(checks)
        require({p: sha(b) for p, b in files(source).items()} == receipt["source"], "canonical kit source changed")
        receipt["resolved"] = resolved
        receipt["checkout"] = identity
        receipt["status"] = "passed"
    except Exception as error:
        receipt["status"] = "failed"
        receipt["error"] = str(error)
        raise
    finally:
        save()
    print(json.dumps({"status": receipt["status"], "receipt": str(output / "receipt.json"),
        "debug_checks": receipt["debug_checks"], "release_checks": receipt["release_checks"]}, indent=2))


if __name__ == "__main__":
    main()
