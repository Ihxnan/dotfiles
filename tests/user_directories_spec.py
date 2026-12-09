#!/usr/bin/env python3
"""Verify deployed XDG paths survive the first directory update."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = "\n".join(line for line in (ROOT / "run_onchange_after_setup-user-directories.sh.tmpl").read_text().splitlines()
                   if not line.startswith("{{") and not line.startswith("# directories-checksum:"))

class UserDirectoriesTests(unittest.TestCase):
    def test_fresh_home_and_repeat_preserve_directories(self):
        with tempfile.TemporaryDirectory(prefix="xdg-setup-") as tmp:
            home = Path(tmp) / "test user"
            config = home / ".config"
            config.mkdir(parents=True)
            shutil.copy2(ROOT / "dot_config/private_user-dirs.dirs", config / "user-dirs.dirs")
            env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(config))
            for _ in range(2):
                subprocess.run(["bash", "-c", SCRIPT], env=env, check=True)
            for name in ("Desktop", "Downloads", "Templates", "Documents", "Music", "Pictures", "Videos"):
                self.assertTrue((home / name).is_dir())
            if shutil.which("xdg-user-dirs-update"):
                subprocess.run(["xdg-user-dirs-update"], env=env, check=True)
                self.assertIn('XDG_PICTURES_DIR="$HOME/Pictures"', (config / "user-dirs.dirs").read_text())

    def test_configuration_is_not_executed(self):
        with tempfile.TemporaryDirectory(prefix="xdg-setup-") as tmp:
            home = Path(tmp)
            config = home / ".config"
            config.mkdir()
            marker = home / "executed"
            (config / "user-dirs.dirs").write_text(f'XDG_DOWNLOAD_DIR="$(touch {marker})"\n')
            result = subprocess.run(["bash", "-c", SCRIPT], env=dict(os.environ, HOME=str(home),
                                    XDG_CONFIG_HOME=str(config)), capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(marker.exists())

if __name__ == "__main__":
    unittest.main()
