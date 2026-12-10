#!/usr/bin/env python3
"""Unit tests for the global APK art budget gate."""

from __future__ import annotations

import sys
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
        self.assertLess(summary["usage_percent"], 25.0)
        self.assertGreaterEqual(len(summary["files"]), 3)


if __name__ == "__main__":
    unittest.main()
