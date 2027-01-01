#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Copy canonical recipes to a NEW outside-checkout directory and run SwiftPM.

Writes: source copy, isolated cache/config/security/scratch, logs, receipt.json.
Resolves the kit's exact public Swift-JSON and Swift-JSON-Macros versions over HTTPS. No installation or
personal settings edits. Runs on macOS and on Linux; only the macOS run covers the Apple toolchain.
Use the supported Swift toolchain in PATH/DEVELOPER_DIR before invoking.
"""
import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Scripts"))
from validate_developer_kit import (CHECK_IDS, LIBRARY_VERSION, MACRO_CHECK_IDS, MACRO_PRODUCT_ORDER, MACRO_REPOSITORY,
                                    MACRO_STABLE, MACRO_SUMMARY, MACRO_TREE, MACRO_VERSION, PRODUCTS, RECIPES,
                                    REPOSITORY, STABLE, TREE, files, require, sha, validate_plugin)

SOURCE_FILES = 1812
SOURCE_MAP_SHA256 = "bc2978c737b4a30fafcc56ac5a82c181ba4a5c387dbf8a339474cd7ba0daff0b"
SUMMARY = "KIT_RECIPES passed recipes=%d libraries=%d" % (len(RECIPES), len(PRODUCTS))

def exact_checks(text, identifiers=CHECK_IDS, summary=SUMMARY):
    checks = [line for line in text.splitlines() if line.startswith("KIT_CHECK ")]
    require(checks == ["KIT_CHECK " + name + " passed" for name in identifiers] and text.splitlines().count(summary) == 1,
            "exact recipe assertion identity/completion mismatch")
    return checks


def run_macros(run, swift, flags, output):
    """Runs the macro consumer against the exact public macro package and returns its assertion count."""
    run("macro-resolve", [swift, "package", *flags, "resolve"])
    pins = {pin["location"]: pin["state"] for pin in json.loads((output / "MacrosConsumer/Package.resolved").read_text())["pins"]}
    require(set(pins) == {REPOSITORY + ".git", MACRO_REPOSITORY + ".git", "https://github.com/swiftlang/swift-syntax.git"}
            and pins[REPOSITORY + ".git"] == {"revision": STABLE, "version": LIBRARY_VERSION}
            and pins[MACRO_REPOSITORY + ".git"] == {"revision": MACRO_STABLE, "version": MACRO_VERSION}, "macro pin mismatch")
    checkout = output / "MacrosScratch/checkouts/Swift-JSON-Macros"
    def verify(label):
        require(run(label + "-identity", ["git", "log", "-1", "--format=%H %T"], cwd=checkout).decode().strip()
                == MACRO_STABLE + " " + MACRO_TREE, "macro checkout identity mismatch")
        require(not run(label + "-status", ["git", "status", "--porcelain"], cwd=checkout).strip(), "macro source changed")
    verify("macro-before")
    compatibility = json.loads((ROOT / "plugins/swift-json/skills/swift-json/references/compatibility.json").read_text())
    for recipe in compatibility["macro_recipes"]:
        for source in recipe["sources"]:
            require(sha((checkout / source["path"]).read_bytes()) == source["sha256"], "macro source hash mismatch: " + source["path"])
    graph = json.loads(run("macro-inventory", [swift, "package", "--package-path", str(checkout), "dump-package"]))
    require([p["name"] for p in graph["products"]] == MACRO_PRODUCT_ORDER, "macro product inventory mismatch")
    for configuration in ["debug", "release"]:
        text = run("macro-" + configuration, [swift, "run", *flags, "-c", configuration, "MacrosConsumer"]).decode()
        count = len(exact_checks(text, MACRO_CHECK_IDS, MACRO_SUMMARY))
        verify("macro-" + configuration)
    return count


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
    macro_source = plugin / "skills/swift-json/assets/macros-consumer"
    shutil.copytree(source, output / "Consumer")
    shutil.copytree(macro_source, output / "MacrosConsumer")
    receipt = {"schema_version": 1, "status": "running", "commands": [], "environment": {
        key: os.environ[key] for key in ("DEVELOPER_DIR", "SDKROOT") if key in os.environ},
        "source": {p: sha(b) for p, b in files(source).items()},
        "macro_source": {p: sha(b) for p, b in files(macro_source).items()}}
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
        linux = platform.system() == "Linux"
        locate = ["sh", "-c", "command -v swift"] if linux else ["xcrun", "--find", "swift"]
        swift = run("swift-path", locate).decode().strip()
        require(Path(swift).is_file(), "missing selected Swift executable")
        run("swift-version", [swift, "--version"])
        if not linux:
            run("native-preflight", [sys.executable, "-B", str(ROOT / "Scripts/preflight.py"),
                "--output", str(output / "preflight.json")], cwd=ROOT)
        receipt["platform"] = platform.platform()
        def package_flags(package, scratch):
            return ["--package-path", str(output / package), "--cache-path", str(output / "Cache"),
                    "--config-path", str(output / "Config"), "--security-path", str(output / "Security"),
                    "--scratch-path", str(output / scratch)]
        flags = package_flags("Consumer", "Scratch")
        # The isolated config has no preexisting mirrors. Also query effective SwiftPM behavior.
        for label, original in [("effective-mirror", REPOSITORY), ("effective-macro-mirror", MACRO_REPOSITORY)]:
            mirror = run(label, [swift, "package", *flags, "config", "get-mirror", "--original", original + ".git"],
                         allowed=(1,))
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
            require(len(names) == len(set(names)) == SOURCE_FILES, "exact released source population mismatch")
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
        receipt["macro_checks"] = run_macros(run, swift, package_flags("MacrosConsumer", "MacrosScratch"), output)
        require({p: sha(b) for p, b in files(macro_source).items()} == receipt["macro_source"], "canonical macro source changed")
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
        "debug_checks": receipt["debug_checks"], "release_checks": receipt["release_checks"],
        "macro_checks": receipt["macro_checks"]}, indent=2))


if __name__ == "__main__":
    main()
