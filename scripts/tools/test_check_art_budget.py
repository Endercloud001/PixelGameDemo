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
        tiles = Path("assets/sprites/tiles/room_tileset_32_meta.json")
        (self.root / tiles).parent.mkdir(parents=True)
        shutil.copyfile(REPO_ROOT / tiles, self.root / tiles)
        for tile in json.loads((self.root / tiles).read_text())["themes"].values():
            self.write_png(tile["path"], 1)
        rooms = json.loads((self.root / "data/art/rooms.json").read_text(encoding="utf-8"))
        self.formal_room_bytes = 0
        for field in ("tileset_path", "far_parallax_path", "near_parallax_path"):
            path = rooms["l1_ancient"][field]
            shutil.copyfile(REPO_ROOT / path, self.root / path)
            self.formal_room_bytes += (self.root / path).stat().st_size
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
        meta_path = f"assets/sprites/enemies/{tier}/{enemy_id}/fixture.json"
        meta = json.loads((REPO_ROOT / "assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json").read_text())
        meta["body_sheet"]["path"] = paths[0]
        (self.root / meta_path).write_text(json.dumps(meta))
        self.spec["enemy_sprites"][enemy_id] = {"tier": tier, "pngs": paths, "meta_json": meta_path}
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
        self.assertEqual(summary["total_bytes"], 2_031_005 + self.formal_room_bytes)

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

    def test_runtime_png_under_exportable_subdirectories_counts_once(self) -> None:
        for name in ("third_party/runtime", "art_work/runtime", "assets/runtime"):
            path = f"{name}/body.png"
            self.write_png(path, 20_121)
            (self.root / "runtime.tres").write_text(f'[ext_resource path="res://{path}"]')
            ok, errors, summary = self.evaluate()
            self.assertTrue(ok, errors)
            self.assertEqual(summary["total_bytes"], 51_126 + self.formal_room_bytes, name)
            (self.root / path).unlink()

    def test_root_resource_and_unknown_fields_cannot_hide_offline_dependencies(self) -> None:
        self.write_png("third_party/offline/x.png", 41)
        (self.root / "third_party/offline/.gdignore").touch()
        for path in ["third_party/offline/x.png", "assets/../docs/images/anchors/z.PNG",
                     "art_work/../docs/images/anchors/z.png", "docs\\images\\anchors\\z.png",
                     "tests/runtime.png", "reports/sprite.png", ".hidden/sprite.png"]:
            with self.subTest(path=path):
                (self.root / "runtime.tres").write_text(f'[ext_resource path="res://{path}"]')
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                self.assertIn("runtime.tres", str(errors))
        (self.root / "runtime.tres").unlink()
        self.spec["other"] = [{"unknown": "res://third_party/offline/x.png"}]
        self.assertFalse(self.evaluate()[0])

    def test_missing_boss_metadata_names_the_table_id_and_field(self) -> None:
        del self.spec["boss_prototypes"]["chimera_boss"]["meta_json"]
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        for token in ("l1.json", "chimera_boss", "meta_json"):
            self.assertIn(token, str(errors))

    def test_bad_pose_and_dangling_cues_are_rejected_by_both_gates(self) -> None:
        import check_art_quality as quality
        self.evaluate()
        for name, path, field in [
            ("chimera_boss", self.spec["boss_prototypes"]["chimera_boss"]["meta_json"], "poses"),
            ("hermo", "assets/sprites/player/catgirl_96_meta.json", "actions"),
        ]:
            with self.subTest(name=name):
                target = self.root / path
                original = target.read_bytes()
                meta = json.loads(original)
                if field == "poses":
                    meta[field]["idle"][0]["part"] = "absent"
                else:
                    meta[field]["attack"]["cues"] = [[999, 4]]
                target.write_text(json.dumps(meta))
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok)
                for token in (path.split("/")[-1], name, field):
                    self.assertIn(token, str(errors))
                with self.assertRaisesRegex(ValueError, field):
                    quality.registered_assets(self.root)
                target.write_bytes(original)

    def test_enemy_registration_requires_loadable_metadata(self) -> None:
        self.register("bat", "regular_enemy", {"body": 1})
        self.spec["enemy_sprites"]["bat"].pop("meta_json", None)
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertIn("bat.meta_json", str(errors))

    def test_missing_room_texture_identifies_the_theme_and_path(self) -> None:
        path = "assets/sprites/tiles/room_theme_robot_32_proto.png"
        target = self.root / path
        if target.exists():
            target.unlink()
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        for token in ("l2b_lab", "room_tileset_32_meta.json", path):
            self.assertIn(token, str(errors))

    def test_formal_room_textures_are_scanned_and_corrupt_png_fails(self) -> None:
        import check_art_quality as quality

        rooms = json.loads((self.root / "data/art/rooms.json").read_text(encoding="utf-8"))
        theme = rooms["l1_ancient"]
        ok, errors, _ = self.evaluate()
        self.assertTrue(ok, errors)
        scanned = quality.registered_assets(self.root)
        for field in ("tileset_path", "far_parallax_path", "near_parallax_path"):
            self.assertIn(self.root / theme[field], scanned)
        (self.root / theme["near_parallax_path"]).write_bytes(b"broken PNG")
        ok, errors, _ = self.evaluate()
        self.assertFalse(ok)
        self.assertIn("near_parallax_path", str(errors))
        with self.assertRaisesRegex(ValueError, "rooms.json.*l1_ancient.*near_parallax_path"):
            quality.registered_assets(self.root)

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
        total = 31_005 + self.formal_room_bytes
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

    def test_bad_tables_and_theme_dependencies_name_file_id_and_field(self) -> None:
        import check_art_quality as quality

        cases = [
            ("data/art_spec.json", lambda d: d.pop("room_themes", None), ("art_spec.json", "index", "room_themes")),
            ("data/art/characters/hermo.json", lambda d: d.pop("outfits", None), ("hermo.json", "hermo", "outfits")),
            ("data/art/floors/l1.json", lambda d: d.pop("boss_prototypes", None), ("l1.json", "l1", "boss_prototypes")),
            ("data/art/rooms.json", lambda d: d["l2a_baroque"].update({"prototype_theme": "unknown"}), ("rooms.json", "l2a_baroque", "prototype_theme")),
            ("data/art/rooms.json", lambda d: d["l1_ancient"].update({"far_parallax_path": "assets/sprites/tiles/missing.png"}), ("rooms.json", "l1_ancient", "far_parallax_path", "missing.png")),
            ("data/art/rooms.json", lambda d: d["l1_ancient"].pop("near_parallax_path"), ("rooms.json", "l1_ancient", "near_parallax_path")),
            ("data/art/rooms.json", lambda d: d["l1_ancient"].update({"tileset_path": 4}), ("rooms.json", "l1_ancient", "tileset_path")),
            ("data/art/rooms.json", lambda d: d["l1_ancient"].update({"near_parallax_path": d["l1_ancient"]["far_parallax_path"]}), ("rooms.json", "l1_ancient", "near_parallax_path", "重复")),
            ("data/art/rooms.json", lambda d: d["l1_ancient"].update({"background_rgb": [10, 35, 256]}), ("rooms.json", "l1_ancient", "background_rgb")),
            ("assets/sprites/tiles/room_tileset_32_meta.json", lambda d: d["themes"]["default"].update({"path": "assets/sprites/tiles/missing_default.png"}), ("room_tileset_32_meta.json", "l1_ancient", "themes.default.path")),
            ("assets/sprites/tiles/room_tileset_32_meta.json", lambda d: d.pop("themes", None), ("room_tileset_32_meta.json", "tiles", "themes")),
        ]
        for rel, mutator, tokens in cases:
            with self.subTest(rel=rel, tokens=tokens):
                target = self.root / rel
                original = target.read_bytes()
                try:
                    data = json.loads(original)
                    mutator(data)
                    target.write_text(json.dumps(data), encoding="utf-8")
                    ok, errors, _ = self.evaluate() if rel != "data/art/floors/l1.json" else gate.evaluate_art_budget(self.root)
                    self.assertFalse(ok)
                    for token in tokens:
                        self.assertIn(token, str(errors))
                    with self.assertRaises(ValueError) as ctx:
                        quality.registered_assets(self.root)
                    for token in tokens:
                        self.assertIn(token, str(ctx.exception))
                finally:
                    target.write_bytes(original)

    def test_moved_runtime_png_in_arbitrary_dir_counts_and_offline_refs_fail(self) -> None:
        base_ok, base_errors, base_summary = self.evaluate()
        self.assertTrue(base_ok, base_errors)
        base_bytes = base_summary["total_bytes"]
        limit = base_summary["total_limit_bytes"]

        for directory in ("scripts/moved_runtime", "scenes/moved_runtime", "data/moved_runtime", "third_party/runtime", "art_work/runtime"):
            moved = f"{directory}/unregistered.png"
            try:
                self.write_png(moved, limit - base_bytes + 1)
                ok, errors, summary = self.evaluate()
                self.assertFalse(ok, directory)
                self.assertEqual(summary["total_bytes"], limit + 1, directory)
                self.assertIn("超标", str(errors))
            finally:
                moved_path = self.root / moved
                if moved_path.exists():
                    moved_path.unlink()

        for ref in ("res://docs/images/neko_reference.jpg", "res://docs/images/Lina.jpeg", "res://docs/images/anchors/catgirl_anchor_96.png"):
            probe = self.root / "scripts/bad_ref.gd"
            try:
                probe.write_text(f'const X := "{ref}"\n', encoding="utf-8")
                ok, errors, _ = self.evaluate()
                self.assertFalse(ok, ref)
                self.assertIn("bad_ref.gd", str(errors))
            finally:
                if probe.exists():
                    probe.unlink()

    def test_table_fields_reject_res_prefix_while_scenes_keep_res_prefix(self) -> None:
        import check_art_quality as quality

        scene = self.root / "scenes/valid_res_ref.tscn"
        scene.parent.mkdir(parents=True, exist_ok=True)
        scene.write_text('[ext_resource type="Texture2D" path="res://assets/sprites/player/catgirl_body_96_sheet.png" id="1"]\n', encoding="utf-8")
        try:
            ok, errors, _ = self.evaluate()
            self.assertTrue(ok, errors)
        finally:
            scene.unlink()

        res_cases = [
            ("data/art_spec.json", lambda d: d.update({"room_themes": "res://data/art/rooms.json"}), ("art_spec.json", "index", "room_themes")),
            ("data/art_spec.json", lambda d: d["playable_characters"].update({"hermo": "res://data/art/characters/hermo.json"}), ("art_spec.json", "hermo", "playable_characters.hermo")),
            ("data/art_spec.json", lambda d: d["floors"].update({"l1": "res://data/art/floors/l1.json"}), ("art_spec.json", "l1", "floors.l1")),
            ("data/art/characters/hermo.json", lambda d: d["outfits"]["default"].update({"body_sheet_png": "res://assets/sprites/player/catgirl_body_96_sheet.png"}), ("hermo.json", "hermo.default", "body_sheet_png")),
            ("data/art/characters/hermo.json", lambda d: d.update({"anchor_png": "res://docs/images/anchors/catgirl_anchor_96.png"}), ("hermo.json", "hermo", "anchor_png")),
            ("data/art/floors/l1.json", lambda d: d["boss_prototypes"]["chimera_boss"].update({"atlas_png": "res://assets/sprites/enemies/chimera_boss_parts.png"}), ("l1.json", "chimera_boss", "atlas_png")),
        ]
        for rel, mutator, tokens in res_cases:
            with self.subTest(rel=rel, tokens=tokens):
                target = self.root / rel
                original = target.read_bytes()
                try:
                    data = json.loads(original)
                    mutator(data)
                    target.write_text(json.dumps(data), encoding="utf-8")
                    ok, errors, _ = self.evaluate() if rel != "data/art/floors/l1.json" else gate.evaluate_art_budget(self.root)
                    self.assertFalse(ok, tokens)
                    for token in tokens:
                        self.assertIn(token, str(errors))
                    with self.assertRaises(ValueError) as ctx:
                        quality.registered_assets(self.root)
                    for token in tokens:
                        self.assertIn(token, str(ctx.exception))
                finally:
                    target.write_bytes(original)

    def test_null_and_non_object_tables_fail_without_attribute_error_and_check_fallback_anchor(self) -> None:
        import check_art_quality as quality

        for raw in ("null", "[]", '"bad"'):
            for rel, tokens in (
                ("data/art/characters/hermo.json", ("hermo.json", "hermo", "character")),
                ("data/art/floors/l1.json", ("l1.json", "l1", "floor")),
                ("data/art/rooms.json", ("rooms.json", "themes", "room_themes")),
                ("data/art_spec.json", ("art_spec.json", "index", "root")),
            ):
                with self.subTest(rel=rel, raw=raw):
                    target = self.root / rel
                    original = target.read_bytes()
                    try:
                        target.write_text(raw, encoding="utf-8")
                        ok, errors, _ = self.evaluate() if rel != "data/art/floors/l1.json" else gate.evaluate_art_budget(self.root)
                        self.assertFalse(ok)
                        for token in tokens:
                            self.assertIn(token, str(errors))
                        if rel == "data/art/floors/l1.json":
                            with self.assertRaises(ValueError) as ctx:
                                quality.registered_assets(self.root)
                            for token in tokens:
                                self.assertIn(token, str(ctx.exception))
                        else:
                            self.part.write_text(json.dumps(self.spec), encoding="utf-8")
                            with self.assertRaises(ValueError) as ctx:
                                quality.registered_assets(self.root)
                            for token in tokens:
                                self.assertIn(token, str(ctx.exception))
                    finally:
                        target.write_bytes(original)

        lina_path = self.root / "data/art/characters/lina.json"
        original_lina = lina_path.read_bytes()
        try:
            lina = json.loads(original_lina)
            lina["anchor_png"] = "assets/sprites/player/catgirl_body_96_sheet.png"
            lina_path.write_text(json.dumps(lina), encoding="utf-8")
            ok, errors, _ = self.evaluate()
            self.assertFalse(ok)
            for token in ("lina.json", "lina", "anchor_png"):
                self.assertIn(token, str(errors))
            lina["anchor_png"] = "docs/images/anchors/catgirl_anchor_96.png"
            lina_path.write_text(json.dumps(lina), encoding="utf-8")
            ok, errors, _ = self.evaluate()
            self.assertTrue(ok, errors)
        finally:
            lina_path.write_bytes(original_lina)

    def test_duplicate_json_key_in_same_object_fails_while_nested_escapes_and_strings_pass(self) -> None:
        import check_art_quality as quality

        hermo_path = self.root / "data/art/characters/hermo.json"
        original = hermo_path.read_bytes()
        try:
            # 1. 同一对象重复键应被拒绝并定位文件与字段
            dup_text = '{"id": "hermo", "id": "lina", "prototype_fallback": "hermo"}'
            hermo_path.write_text(dup_text, encoding="utf-8")
            ok, errors, _ = self.evaluate()
            self.assertFalse(ok)
            self.assertIn("hermo.json", str(errors))
            self.assertIn("id", str(errors))
            with self.assertRaises(ValueError) as ctx:
                quality.registered_assets(self.root)
            self.assertIn("hermo.json", str(ctx.exception))
            self.assertIn("id", str(ctx.exception))
        finally:
            hermo_path.write_bytes(original)

        # 2. 嵌套对象同名、转义字符和字符串内文本不误报
        valid_text = original.decode("utf-8").rstrip()[:-1] + ', "extra": {"a": {"x": "{\\"x\\": 1, \\"x\\": 2}"}, "b": {"x": "a\\\\\\"b"}}}'
        try:
            hermo_path.write_text(valid_text, encoding="utf-8")
            ok, errors, _ = self.evaluate()
            self.assertTrue(ok, errors)
        finally:
            hermo_path.write_bytes(original)

    def test_suffix_and_element_type_guards_match_godot_case_and_report_diagnostics(self) -> None:
        import shutil
        import check_art_quality as quality

        self.register("fern_beetle", "regular_enemy", {"fern_beetle_sheet": 1})
        ok_base, err_base, _ = self.evaluate()
        self.assertTrue(ok_base, err_base)

        index_path = self.root / "data/art_spec.json"
        orig_index = index_path.read_bytes()
        for rel_src, field_key, tokens in (
            ("data/art/rooms.json", ("room_themes",), ("art_spec.json", "index", "room_themes")),
            ("data/art/characters/hermo.json", ("playable_characters", "hermo"), ("art_spec.json", "hermo", "playable_characters.hermo")),
            ("data/art/floors/l1.json", ("floors", "l1"), ("art_spec.json", "l1", "floors.l1")),
        ):
            for bad_ext in (".txt", ".JSON"):
                with self.subTest(rel_src=rel_src, bad_ext=bad_ext):
                    src = self.root / rel_src
                    dest = src.with_suffix(bad_ext)
                    created_copy = bad_ext == ".txt"
                    if created_copy:
                        shutil.copyfile(src, dest)
                    try:
                        data = json.loads(orig_index)
                        if len(field_key) == 1:
                            data[field_key[0]] = dest.relative_to(self.root).as_posix()
                        else:
                            data[field_key[0]][field_key[1]] = dest.relative_to(self.root).as_posix()
                        index_path.write_text(json.dumps(data), encoding="utf-8")
                        ok, errors, _ = gate.evaluate_art_budget(self.root)
                        self.assertFalse(ok, (rel_src, bad_ext))
                        for token in tokens:
                            self.assertIn(token, str(errors))
                        with self.assertRaises(ValueError) as ctx:
                            quality.registered_assets(self.root)
                        for token in tokens:
                            self.assertIn(token, str(ctx.exception))
                    finally:
                        if created_copy:
                            dest.unlink(missing_ok=True)
                        index_path.write_bytes(orig_index)

        l1_path = self.root / "data/art/floors/l1.json"
        orig_l1 = l1_path.read_bytes()
        for extra in ("data/art/rooms.json", "assets/sprites/enemies/fern_beetle/fern_beetle_sheet.PNG", {}, []):
            with self.subTest(extra=repr(extra)):
                try:
                    l1_data = json.loads(orig_l1)
                    l1_data["enemy_sprites"]["fern_beetle"]["pngs"].append(extra)
                    l1_path.write_text(json.dumps(l1_data), encoding="utf-8")
                    ok, errors, _ = gate.evaluate_art_budget(self.root)
                    self.assertFalse(ok, repr(extra))
                    for token in ("l1.json", "fern_beetle", "pngs"):
                        self.assertIn(token, str(errors))
                    with self.assertRaises(ValueError) as ctx:
                        quality.registered_assets(self.root)
                    for token in ("l1.json", "fern_beetle", "pngs"):
                        self.assertIn(token, str(ctx.exception))
                finally:
                    l1_path.write_bytes(orig_l1)

        lina_path = self.root / "data/art/characters/lina.json"
        orig_lina = lina_path.read_bytes()
        for bad_fb in ([], {}, 123):
            with self.subTest(bad_fb=repr(bad_fb)):
                try:
                    lina_path.write_text(json.dumps({"id": "lina", "prototype_fallback": bad_fb}), encoding="utf-8")
                    ok, errors, _ = self.evaluate()
                    self.assertFalse(ok, repr(bad_fb))
                    for token in ("lina.json", "lina", "prototype_fallback"):
                        self.assertIn(token, str(errors))
                    with self.assertRaises(ValueError) as ctx:
                        quality.registered_assets(self.root)
                    for token in ("lina.json", "lina", "prototype_fallback"):
                        self.assertIn(token, str(ctx.exception))
                finally:
                    lina_path.write_bytes(orig_lina)


if __name__ == "__main__":
    unittest.main()
