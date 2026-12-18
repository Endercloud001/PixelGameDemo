#!/usr/bin/env python3
"""Unit tests for the global APK art budget gate."""

from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_art_budget as gate

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestCheckArtBudget(unittest.TestCase):
    def test_current_worktree_passes_art_budget_gate(self) -> None:
        ok, errors, summary = gate.evaluate_art_budget(REPO_ROOT)
        self.assertTrue(ok, f"Art budget gate failed: {errors}")
        self.assertGreater(summary["total_bytes"], 0)
        self.assertLessEqual(summary["total_bytes"], summary["total_limit_bytes"])
        self.assertGreaterEqual(len(summary["files"]), 3)


class TestEnemyArtBudget(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        shutil.copytree(REPO_ROOT / "data/art", self.root / "data/art")
        self.part = self.root / "data/art/floors/l1.json"
        row = json.loads((self.root / "data/art/characters/hermo.json").read_text(encoding="utf-8"))
        player = row["outfits"]["default"]
        for path in (row["anchor_png"], player["meta_json"]):
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO_ROOT / path, self.root / path)
        self.spec = json.loads(self.part.read_text(encoding="utf-8"))
        self.spec["enemy_sprites"] = {}
        shutil.copyfile(REPO_ROOT / "data/art_spec.json", self.root / "data/art_spec.json")
        meta = self.spec["boss_prototypes"]["chimera_boss"]["meta_json"]
        (self.root / meta).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO_ROOT / meta, self.root / meta)
        self.write_png(player["body_sheet_png"], 1)
        self.write_png(player["weapon_sheet_png"], 1)
        # 实际 Boss 文件可以大于两类敌人配额，仍走自己的图集上限。
        self.write_png(self.spec["boss_prototypes"]["chimera_boss"]["atlas_png"], 31_000)

    def write_png(self, path: str, size: int) -> None:
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b"x" * size)

    def register(self, enemy_id: str, tier: str, sheets: dict[str, int]) -> list[str]:
        paths = []
        for name, size in sheets.items():
            path = f"assets/sprites/enemies/{tier}/{enemy_id}/{name}.png"
            self.write_png(path, size)
            paths.append(path)
        self.spec["enemy_sprites"][enemy_id] = {"tier": tier, "pngs": paths}
        return paths

    def evaluate(self) -> tuple[bool, list[str], dict]:
        self.part.write_text(json.dumps(self.spec), encoding="utf-8")
        return gate.evaluate_art_budget(self.root)

    def test_moved_runtime_png_still_counts_even_with_an_unknown_field(self) -> None:
        path = "scenes/effects/spark.PNG"
        self.spec["unfamiliar_field"] = "res://" + path
        self.write_png(path, 2_000_000)
        ok, errors, summary = self.evaluate()
        self.assertFalse(ok, errors)
        self.assertEqual(summary["total_bytes"], 2_031_002)

    def test_runtime_dependency_on_offline_anchor_is_rejected(self) -> None:
        scene = self.root / "scenes/borrowed.tscn"
        scene.parent.mkdir()
        scene.write_text('[ext_resource path="res://docs/images/anchors/catgirl_anchor_96.png"]')
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertIn("borrowed.tscn", str(errors))

    def test_two_floor_ids_cannot_share_a_registration_file(self) -> None:
        index = self.root / "data/art_spec.json"
        spec = json.loads(index.read_text(encoding="utf-8"))
        spec["floors"]["l3"] = spec["floors"]["l2b"]
        index.write_text(json.dumps(spec), encoding="utf-8")
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok, errors)
        self.assertIn("l3", str(errors))

    def test_stage7_total_accepts_exact_limit_and_rejects_one_extra_byte(self) -> None:
        limit = 2_000_000
        ok, errors, summary = self.evaluate()
        self.assertTrue(ok, errors)
        self.assertEqual(summary["total_limit_bytes"], limit)
        remaining = limit - summary["total_bytes"]
        path = "assets/sprites/backgrounds/l1/forest.png"
        self.write_png(path, remaining)
        ok, errors, summary = self.evaluate()
        self.assertTrue(ok, errors)
        self.assertEqual(summary["remaining_bytes"], 0)
        self.write_png(path, remaining + 1)
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertEqual(len(errors), 1)
        self.assertIn("2000001 B > 2000000 B", errors[0])

    def test_each_tier_accepts_exact_limit_and_rejects_one_extra_byte(self) -> None:
        for tier, limit in (("regular_enemy", 18_432), ("elite_enemy", 28_672)):
            with self.subTest(tier=tier):
                paths = self.register(tier, tier, {"body": limit - 1, "parts/claw": 1})
                ok, errors, _ = self.evaluate()
                self.assertTrue(ok, errors)
                self.write_png(paths[1], 2)
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                self.assertEqual(len(errors), 1)
                self.assertIn(f"{limit + 1} B > {limit} B", errors[0])
                self.write_png(paths[1], 1)

    def test_same_tier_budgets_each_enemy_and_total_counts_each_file_once(self) -> None:
        total = 31_002
        for tier, limit in (("regular_enemy", 18_432), ("elite_enemy", 28_672)):
            with self.subTest(tier=tier):
                sheet = {"body": limit}
                self.register(f"{tier}_a", tier, sheet)
                second = self.register(f"{tier}_b", tier, sheet)[0]
                total += 2 * limit
                ok, errors, summary = self.evaluate()
                self.assertTrue(ok, errors)
                self.assertEqual(summary["total_bytes"], total)
                self.write_png(second, limit + 1)
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                self.assertEqual(len(errors), 1)
                self.assertIn(f"{tier}_b", errors[0])
                self.write_png(second, limit)

    def test_missing_registered_png_fails(self) -> None:
        paths = self.register("bat", "regular_enemy", {"body": 2, "wing": 1})
        (self.root / paths[1]).unlink()
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertTrue(any("缺少敌人 PNG" in error and paths[1] in error for error in errors), errors)

    def test_unregistered_png_fails_inside_or_outside_class_directory(self) -> None:
        paths = (
            "assets/sprites/enemies/regular_enemy/chaser/body.png",
            "assets/sprites/enemies/elite_typo/guard/body.png",
        )
        for path in paths:
            self.write_png(path, 1)
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        for path in paths:
            self.assertTrue(any("未登记敌人 PNG" in error and path in error for error in errors), errors)

    def test_wrong_tier_registration_fails(self) -> None:
        self.register("guard", "elite_enemy", {"body": 1})
        self.spec["enemy_sprites"]["guard"]["tier"] = "regular_enemy"
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertTrue(any("路径须位于" in error and "regular_enemy/guard/" in error for error in errors), errors)

    def test_misplaced_boss_atlas_cannot_claim_an_enemy_directory(self) -> None:
        atlas = "assets/sprites/enemies/elite_enemy/guard/body.png"
        self.write_png(atlas, 1)
        self.spec["boss_prototypes"]["chimera_boss"]["atlas_png"] = atlas
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertTrue(any("Boss 图集不能放在" in error and atlas in error for error in errors), errors)

    def test_boss_atlas_stays_in_boss_budget(self) -> None:
        ok, errors, _ = self.evaluate()
        self.assertTrue(ok, errors)
        atlas = self.spec["boss_prototypes"]["chimera_boss"]["atlas_png"]
        self.spec["enemy_sprites"]["chimera_boss"] = {"tier": "elite_enemy", "pngs": [atlas]}
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertTrue(any("已登记为 Boss" in error and atlas in error for error in errors), errors)
        self.spec["enemy_sprites"].clear()
        self.write_png(atlas, 40_961)
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertEqual(len(errors), 1)
        self.assertIn("40961 B > 40960 B", errors[0])

    def test_duplicate_png_and_empty_enemy_registration_fail(self) -> None:
        path = self.register("bat", "regular_enemy", {"body": 1})[0]
        self.spec["enemy_sprites"]["bat"]["pngs"].append(path)
        self.spec["enemy_sprites"]["no_art"] = {"tier": "elite_enemy", "pngs": []}
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertTrue(any("重复登记" in error and path in error for error in errors), errors)
        self.assertTrue(any("no_art" in error and "至少" in error for error in errors), errors)


if __name__ == "__main__":
    unittest.main()
