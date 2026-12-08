"""Tests for scripts/configure-antigravity-settings.py."""

import importlib.util
import json
from pathlib import Path
import stat
import tempfile
import unittest

SCRIPT_PATH = (
    Path(__file__).resolve().parent.parent
    / "scripts"
    / "configure-antigravity-settings.py"
)
SPEC = importlib.util.spec_from_file_location("configure_antigravity_settings", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class ConfigureAntigravitySettingsTests(unittest.TestCase):
    def test_creates_missing_settings_with_0600_permissions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / ".gemini" / "antigravity-cli" / "settings.json"
            changed = MODULE.configure(target, "adaptive")
            self.assertTrue(changed)
            self.assertEqual(json.loads(target.read_text()), {"colorScheme": "adaptive"})
            self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)

    def test_merges_into_existing_settings_preserving_other_keys(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "settings.json"
            existing = {
                "model": "Gemini 4 Neon (Medium)",
                "trustedWorkspaces": ["/Users/example/dotfiles"],
                "colorScheme": "dark",
            }
            target.write_text(json.dumps(existing))
            changed = MODULE.configure(target, "adaptive")
            self.assertTrue(changed)
            updated = json.loads(target.read_text())
            self.assertEqual(updated["colorScheme"], "adaptive")
            self.assertEqual(updated["model"], "Gemini 4 Neon (Medium)")
            self.assertEqual(updated["trustedWorkspaces"], ["/Users/example/dotfiles"])
            self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)

    def test_noop_when_already_configured(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "settings.json"
            original = '{"colorScheme": "adaptive", "model": "x"}\n'
            target.write_text(original)
            changed = MODULE.configure(target, "adaptive")
            self.assertFalse(changed)
            self.assertEqual(target.read_text(), original)

    def test_refuses_corrupted_json_without_overwriting(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "settings.json"
            target.write_text("{not valid json")
            with self.assertRaises(json.JSONDecodeError):
                MODULE.configure(target, "adaptive")
            self.assertEqual(target.read_text(), "{not valid json")


if __name__ == "__main__":
    unittest.main()
