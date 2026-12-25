"""Unit tests for ghostty-blur-clip geometry and window matching helpers."""

import importlib.util
from pathlib import Path
import unittest

MODULE_PATH = Path(__file__).resolve().parent.parent / "ghostty-blur-clip.py"


def load_module():
    spec = importlib.util.spec_from_file_location("ghostty_blur_clip", MODULE_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class BlurClipTests(unittest.TestCase):
    def test_unmaximized_csd_extents_leaves_5px_resize_rim(self):
        mod = load_module()
        self.assertEqual(
            mod.compute_clip_rect(824, 624, (12, 12, 12, 12)),
            (7, 7, 810, 610),
        )

    def test_asymmetric_extents_returns_rim_adjusted_rect(self):
        mod = load_module()
        self.assertEqual(
            mod.compute_clip_rect(922, 722, (61, 61, 55, 67)),
            (56, 50, 810, 610),
        )

    def test_small_extents_within_rim_returns_none(self):
        mod = load_module()
        self.assertIsNone(mod.compute_clip_rect(808, 608, (4, 4, 4, 4)))

    def test_zero_extents_when_maximized_returns_none(self):
        mod = load_module()
        self.assertIsNone(mod.compute_clip_rect(1920, 1044, (0, 0, 0, 0)))

    def test_degenerate_dimensions_returns_none(self):
        mod = load_module()
        self.assertIsNone(mod.compute_clip_rect(10, 10, (12, 12, 12, 12)))
        self.assertIsNone(mod.compute_clip_rect(14, 14, (12, 12, 12, 12)))

    def test_is_ghostty_class_matches_wm_class_bytes(self):
        mod = load_module()
        self.assertTrue(mod.is_ghostty_class(b"ghostty\x00com.mitchellh.ghostty\x00"))
        self.assertFalse(mod.is_ghostty_class(b"code\x00Code\x00"))
        self.assertFalse(mod.is_ghostty_class(b""))


if __name__ == "__main__":
    unittest.main()
