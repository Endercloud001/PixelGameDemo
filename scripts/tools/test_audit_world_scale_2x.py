#!/usr/bin/env python3
"""Unit tests for ADR-0008 world scale 2x dry-run auditor and EnemyProfile multi-hitbox extension."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_world_scale_2x as auditor

REPO_ROOT = Path(__file__).resolve().parents[2]


class TestAuditWorldScale2x(unittest.TestCase):
    def test_physics_feel_invariance(self) -> None:
        report = auditor.audit_migration(REPO_ROOT)
        inv = report["physics_invariance"]
        self.assertEqual(report["room_01_camera_zoom"]["current"], [2, 2])
        self.assertEqual(report["room_01_camera_zoom"]["target_2x"], [1, 1])
        self.assertAlmostEqual(inv["jump_rise_delta"], 0.0, places=6)
        self.assertAlmostEqual(inv["jump_height_ratio"], 2.0, places=6)

    def test_enemy_profile_declares_optional_multi_hitbox_fields(self) -> None:
        ep_txt = (REPO_ROOT / "scripts/actors/enemy_profile.gd").read_text(encoding="utf-8")
        for field in ('"contact_box"', '"hurtbox_rects"', '"attack_box"'):
            self.assertIn(field, ep_txt, f"EnemyProfile missing optional field {field}")
        for fn in ("resolve_contact_box", "resolve_hurtboxes", "resolve_attack_box"):
            self.assertIn(f"static func {fn}", ep_txt, f"EnemyProfile missing helper {fn}")




    def test_room_01_scale2x_scene_and_helper_match_adr_0008(self) -> None:
        scene = (REPO_ROOT / "scenes/rooms/room_01_scale2x.tscn").read_text(encoding="utf-8")
        self.assertIn("world_scale = 2.0", scene)
        self.assertIn("zoom = Vector2(1, 1)", scene)
        self.assertIn("size = Vector2(1280, 32)", scene)
        self.assertIn("size = Vector2(144, 12)", scene)
        self.assertIn("min_x = 320.0", scene)
        self.assertIn("max_x = 960.0", scene)
        self.assertIn("fixed_y = 180.0", scene)
        self.assertIn("deadzone_width = 48.0", scene)
        helper = (REPO_ROOT / "scripts/rooms/world_scale_2x.gd").read_text(encoding="utf-8")
        self.assertIn("class_name WorldScale2x", helper)
        self.assertIn("build_scaled_parameters", helper)

    def test_enemy_multi_hitbox_wired_into_combat(self) -> None:
        enemy_gd = (REPO_ROOT / "scripts/actors/enemy.gd").read_text(encoding="utf-8")
        for fn in ("get_hurt_base_boxes", "get_hurt_boxes", "get_attack_base_box", "get_attack_box"):
            self.assertIn(fn, enemy_gd)
        room_combat = (REPO_ROOT / "scripts/combat/room_combat.gd").read_text(encoding="utf-8")
        self.assertIn("enemy.get_hurt_boxes()", room_combat)
        self.assertIn("enemy.get_attack_box()", room_combat)
        proj = (REPO_ROOT / "scripts/combat/player_projectile.gd").read_text(encoding="utf-8")
        self.assertIn("enemy.get_hurt_boxes()", proj)

    def test_catgirl_showcase_declares_typed_string_arrays(self) -> None:
        showcase = (REPO_ROOT / "prototypes/catgirl_sheet_loader/catgirl_sheet_showcase.gd").read_text(encoding="utf-8")
        self.assertIn("const ACTION_KEYS: Array[String]", showcase)
        self.assertIn("const WEAPONS: Array[String]", showcase)


if __name__ == "__main__":
    unittest.main()
