#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Focused adversarial checks for the kit's packaging and source boundaries."""
import json
from pathlib import Path
import shutil
import sys
import tarfile
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Scripts"))
from validate_developer_kit import files, read_archive, safe_name, validate_marketplace, validate_plugin, verify_sources, CHECK_IDS, CHECK_SITES, RECIPES
from package_developer_kit import archive
from archive_candidate import files as source_files, archive as source_archive, verify as verify_source_archive


class KitTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="swift-json-kit-test-")
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.plugin = self.folder / "plugin"
        shutil.copytree(ROOT / "plugins/swift-json", self.plugin)

    def manifest(self, transform):
        path = self.plugin / "plugin.json"
        data = json.loads(path.read_text())
        transform(data)
        path.write_text(json.dumps(data))

    def test_canonical_manifest_and_links(self):
        result = validate_plugin(self.plugin)
        self.assertEqual(result["recipes"], 47)
        self.assertEqual(result["macro_recipes"], 3)
        self.assertEqual(result["skill_files"], 13)

    def test_exact_runtime_assertion_population(self):
        from run_recipes import exact_checks
        self.assertEqual(len(CHECK_SITES), 206)
        self.assertEqual(len(CHECK_IDS), 217)
        self.assertEqual(len(set(CHECK_IDS)), 217)
        summary = "KIT_RECIPES passed recipes=47 libraries=15"
        good = ["KIT_CHECK " + name + " passed" for name in CHECK_IDS] + [summary]
        self.assertEqual(len(exact_checks("\n".join(good))), 217)
        for bad in [good[1:], [good[0]] + good, good[:-1], [good[1], good[0]] + good[2:], good + [summary]]:
            with self.subTest(length=len(bad)), self.assertRaisesRegex(ValueError, "identity/completion"):
                exact_checks("\n".join(bad))

    def test_frozen_recipe_assertion_inventory(self):
        self.assertEqual(len(RECIPES), 47)
        self.assertEqual(sum(map(len, RECIPES.values())), 153)

    def test_macro_source_map_and_pins_are_frozen(self):
        path = self.plugin / "skills/swift-json/references/compatibility.json"
        original = path.read_text()
        data = json.loads(original)
        data["macro_recipes"][0]["sources"][0]["sha256"] = "0" * 64
        path.write_text(json.dumps(data, indent=2) + "\n")
        with self.assertRaisesRegex(ValueError, "macro recipe source map"):
            validate_plugin(self.plugin)
        data = json.loads(original)
        data["validated_macros"]["version"] = "2.0.1"
        path.write_text(json.dumps(data, indent=2) + "\n")
        with self.assertRaisesRegex(ValueError, "macro authority"):
            validate_plugin(self.plugin)

    def test_service_component_is_rejected(self):
        self.manifest(lambda x: x.update(hooks="./hooks.json"))
        with self.assertRaisesRegex(ValueError, "component"):
            validate_plugin(self.plugin)

    def test_compatibility_skill_field_is_not_portable_metadata(self):
        self.manifest(lambda x: x.update(skills="./skills"))
        with self.assertRaisesRegex(ValueError, "component"):
            validate_plugin(self.plugin)

    def test_kit_version_drift_is_rejected(self):
        self.manifest(lambda x: x.update(version="0.2.0"))
        with self.assertRaisesRegex(ValueError, "identity"):
            validate_plugin(self.plugin)

    def claude_manifest(self, transform):
        path = self.plugin / ".claude-plugin/plugin.json"
        data = json.loads(path.read_text())
        transform(data)
        path.write_text(json.dumps(data))

    def test_claude_manifest_version_drift_is_rejected(self):
        self.claude_manifest(lambda x: x.update(version="0.1.0"))
        with self.assertRaisesRegex(ValueError, "Claude Code plugin identity"):
            validate_plugin(self.plugin)

    def test_claude_manifest_component_is_rejected(self):
        self.claude_manifest(lambda x: x.update(hooks="./hooks/hooks.json"))
        with self.assertRaisesRegex(ValueError, "component"):
            validate_plugin(self.plugin)

    def test_missing_claude_manifest_is_rejected(self):
        (self.plugin / ".claude-plugin/plugin.json").unlink()
        with self.assertRaisesRegex(ValueError, "unexpected/missing"):
            validate_plugin(self.plugin)

    def test_host_manifest_keyword_disagreement_is_rejected(self):
        self.claude_manifest(lambda x: x.update(keywords=["other"]))
        with self.assertRaisesRegex(ValueError, "disagree"):
            validate_plugin(self.plugin)

    def test_marketplace_entry_drift_is_rejected(self):
        repo = self.folder / "repo"
        (repo / ".claude-plugin").mkdir(parents=True)
        data = json.loads((ROOT / ".claude-plugin/marketplace.json").read_text())
        (repo / ".claude-plugin/marketplace.json").write_text(json.dumps(data))
        self.assertEqual(validate_marketplace(repo)["install"], "swift-json@swift-json")
        for change in [lambda d: d["plugins"][0].update(version="0.1.0"),
                       lambda d: d["plugins"][0].update(source="./elsewhere"),
                       lambda d: d["plugins"][0].update(skills="./skills"),
                       lambda d: d["plugins"].append(dict(d["plugins"][0], name="extra"))]:
            changed = json.loads(json.dumps(data))
            change(changed)
            (repo / ".claude-plugin/marketplace.json").write_text(json.dumps(changed))
            with self.subTest(change=changed), self.assertRaises(ValueError):
                validate_marketplace(repo)

    def test_recipe_source_hash_must_match_pinned_commit(self):
        path = self.plugin / "skills/swift-json/references/compatibility.json"
        data = json.loads(path.read_text())
        data["recipes"][0]["sources"][0]["sha256"] = "0" * 64
        path.write_text(json.dumps(data, indent=2) + "\n")
        result = None
        try:
            result = verify_sources(self.plugin, ROOT)
        except ValueError as error:
            self.assertIn("pinned commit", str(error))
        else:
            self.assertTrue(result.startswith("not_run"), result)

    def test_changed_recipe_cannot_keep_old_hash(self):
        path = self.plugin / "skills/swift-json/assets/consumer/Sources/Consumer/Consumer.swift"
        path.write_text(path.read_text() + "\n// changed consumer\n")
        with self.assertRaisesRegex(ValueError, "stale local source map"):
            validate_plugin(self.plugin)

    def test_broken_reference_is_rejected(self):
        path = self.plugin / "skills/swift-json/references/semantics.md"
        path.write_text(path.read_text() + "\n[Missing](absent.md)\n")
        with self.assertRaisesRegex(ValueError, "broken/escaping"):
            validate_plugin(self.plugin)

    def test_private_marker_is_rejected(self):
        path = self.plugin / "skills/swift-json/references/semantics.md"
        path.write_text(path.read_text() + "\n/private/tmp/private-fixture\n")
        with self.assertRaisesRegex(ValueError, "private marker"):
            validate_plugin(self.plugin)

    def test_escaping_symlink_is_rejected(self):
        (self.plugin / "secret").symlink_to(self.folder.parent)
        with self.assertRaisesRegex(ValueError, "symlink"):
            validate_plugin(self.plugin)

    def test_traversing_and_platform_paths_are_rejected(self):
        for name in ["../secret", "/secret", "x/../../secret", "x//file", "C:/file", "x\\file", "x/./file"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                safe_name(name)

    def test_zip_symlink_is_rejected(self):
        path = self.folder / "symlink.zip"
        with zipfile.ZipFile(path, "w") as out:
            entry = zipfile.ZipInfo("swift-json/link")
            entry.create_system = 3
            entry.external_attr = 0o120777 << 16
            out.writestr(entry, "../../outside")
        with self.assertRaisesRegex(ValueError, "non-regular"):
            read_archive(path)

    def test_zip_traversal_is_rejected_before_extraction(self):
        path = self.folder / "traversal.zip"
        with zipfile.ZipFile(path, "w") as out:
            out.writestr("../outside", "data")
        with self.assertRaisesRegex(ValueError, "unsafe archive path"):
            read_archive(path)

    def test_rebuild_and_canonical_skill_identity(self):
        plugin_files = {"swift-json/" + p: b for p, b in files(self.plugin).items()}
        skill_files = {"swift-json/" + p: b for p, b in files(self.plugin / "skills/swift-json").items()}
        a, b, c = [self.folder / name for name in ("plugin-a.zip", "plugin-b.zip", "skill.zip")]
        archive(a, plugin_files)
        archive(b, plugin_files)
        archive(c, skill_files)
        self.assertEqual(a.read_bytes(), b.read_bytes())
        pa, sa = read_archive(a), read_archive(c)
        self.assertEqual(pa, plugin_files)
        self.assertEqual(sa, skill_files)
        for p, data in skill_files.items():
            self.assertEqual(data, pa[p.replace("swift-json/", "swift-json/skills/swift-json/", 1)])

    def test_archive_replacement_is_refused(self):
        path = self.folder / "existing.zip"
        path.write_bytes(b"preserved")
        with self.assertRaisesRegex(ValueError, "replace"):
            archive(path, {})
        self.assertEqual(path.read_bytes(), b"preserved")


class SourceDistributionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="swift-json-source-kit-test-")
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.root = self.folder / "source"
        self.plugin = self.root / "plugins/swift-json"
        shutil.copytree(ROOT / "plugins/swift-json", self.plugin)

    def selected(self):
        return {p.relative_to(self.root).as_posix(): p.read_bytes() for p in source_files(self.root)}

    def expected(self):
        return {"plugins/swift-json/" + p: b for p, b in files(ROOT / "plugins/swift-json").items()}

    def test_source_inventory_includes_exact_canonical_plugin(self):
        self.assertEqual(self.selected(), self.expected())
        self.assertEqual(len(self.selected()), 16)

    def test_source_inventory_excludes_other_plugins_and_generated_files(self):
        for name in ["plugins/private-local/fixture.txt",
                     "plugins/swift-json/.build/generated.txt",
                     "plugins/swift-json/__pycache__/ignored.pyc",
                     "plugins/swift-json/.DS_Store"]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("excluded fixture")
        self.assertEqual(self.selected(), self.expected())

    def test_source_archive_reproduces_and_verifies_exact_plugin_bytes(self):
        a, b = self.folder / "first.tar.gz", self.folder / "second.tar.gz"
        selected = source_files(self.root)
        source_archive(a, selected, self.root)
        source_archive(b, selected, self.root)
        self.assertEqual(a.read_bytes(), b.read_bytes())
        self.assertEqual(verify_source_archive(a), 17)
        with tarfile.open(a, "r:gz") as source:
            payload = {m.name.removeprefix("Swift-JSON/"): source.extractfile(m).read()
                       for m in source.getmembers() if m.name != "Swift-JSON/MANIFEST.sha256"}
        self.assertEqual(payload, self.expected())

    def test_source_inventory_rejects_plugin_symlink(self):
        outside = self.folder / "outside.txt"
        outside.write_text("outside fixture")
        (self.plugin / "escaping-link").symlink_to(outside)
        with self.assertRaisesRegex(ValueError, "Unexpected symlink"):
            source_files(self.root)


if __name__ == "__main__":
    unittest.main(verbosity=2)
