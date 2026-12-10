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


if __name__ == "__main__":
    unittest.main()
