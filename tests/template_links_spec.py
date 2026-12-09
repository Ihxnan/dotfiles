"""Run with uv run --no-project python -B tests/template_links_spec.py."""
import argparse
import contextlib
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("template_links", REPO / "Github/Template/executable_symlink.py")
links = importlib.util.module_from_spec(spec)
spec.loader.exec_module(links)


class TemplateLinksTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "Template"
        self.source.mkdir()
        self.include = self.root / "include"
        self.include.mkdir()
        self.args = argparse.Namespace(include_dir=self.include, clean=True, dry_run=False, verbose=False)
        self.source_patch = patch.object(links, "SRC_DIR", self.source)
        self.source_patch.start()
        self.addCleanup(self.source_patch.stop)

    def run_cpp(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return links.configure_cpp(self.args)

    def test_cleanup_preserves_unrelated_links_and_removes_deleted_headers(self):
        (self.source / "new.hpp").write_text("// new")
        (self.include / "old").symlink_to(self.source / "deleted.hpp")
        unrelated = self.include / "external"
        unrelated.symlink_to(self.root / "other/header.hpp")
        self.assertEqual(self.run_cpp(), 0)
        self.assertFalse((self.include / "old").is_symlink())
        self.assertTrue(unrelated.is_symlink())
        self.assertEqual((self.include / "new").resolve(), self.source / "new.hpp")
        self.assertEqual(self.run_cpp(), 0)

    def test_conflicting_external_link_is_not_overwritten(self):
        (self.source / "header.hpp").write_text("// header")
        target = self.root / "external.hpp"
        (self.include / "header").symlink_to(target)
        self.assertEqual(self.run_cpp(), 1)
        self.assertEqual(os.readlink(self.include / "header"), str(target))

    def test_python_config_uses_invoking_account_home(self):
        (self.source / "Template").mkdir()
        (self.source / "Template/ihxnan.py").write_text("VALUE = 42\n")
        account = SimpleNamespace(pw_dir=str(self.root / "another-user"), pw_uid=os.getuid(), pw_gid=os.getgid())
        with patch.object(links, "user_account", return_value=account), contextlib.redirect_stdout(io.StringIO()):
            links.configure_python(self.args)
            links.configure_python(self.args)
        home = Path(account.pw_dir)
        self.assertEqual((home / ".local/lib/python/ihxnan.py").read_text(), "VALUE = 42\n")
        self.assertIn(str(home), (home / ".config/fish/conf.d/ihxnan-python.fish").read_text())

    def test_init_uses_current_home(self):
        home = self.root / "different-home"
        template = home / "Github/Template/Template/contest.hpp"
        template.parent.mkdir(parents=True)
        template.write_text("// expected contest template\n")
        work = self.root / "work"
        work.mkdir()
        subprocess.run([os.sys.executable, str(REPO / "dot_local/bin/executable_init"), "-n", "1"], cwd=work, env={**os.environ, "HOME": str(home)}, check=True)
        self.assertEqual((work / "A.cpp").read_text(), template.read_text())

    def test_hook_checksum_tracks_content_rename_and_delete(self):
        source = self.root / "repo with spaces"
        template = source / "Github/Template"
        template.mkdir(parents=True)
        header = template / "sample.hpp"
        header.write_text("// header\n")
        module = template / "ihxnan.py"
        module.write_text("VALUE = 1\n")
        def checksum():
            result = subprocess.run(["chezmoi", "--config", str(self.root / "absent.toml"), "--source", str(source), "execute-template", "--file", str(REPO / "run_onchange_after_symlink-hpp.sh.tmpl")], check=True, text=True, capture_output=True)
            return next(line for line in result.stdout.splitlines() if line.startswith("# template-checksum:"))
        first = checksum()
        module.write_text("VALUE = 2\n")
        second = checksum()
        self.assertNotEqual(first, second)
        header.rename(template / "renamed.hpp")
        third = checksum()
        self.assertNotEqual(second, third)
        module.unlink()
        self.assertNotEqual(third, checksum())

    def test_hook_propagates_sudo_failure(self):
        home = self.root / "home"
        template = home / "Github/Template/symlink.py"
        template.parent.mkdir(parents=True)
        template.touch()
        binary = self.root / "bin"
        binary.mkdir()
        for name, body in [("python3", "exit 0"), ("sudo", "exit 47")]:
            path = binary / name
            path.write_text("#!/bin/sh\n" + body + "\n")
            path.chmod(0o755)
        raw = (REPO / "run_onchange_after_symlink-hpp.sh.tmpl").read_text()
        runtime = raw[raw.index('symlink_py='):raw.index('{{- end }}')]
        result = subprocess.run(["bash", "-euo", "pipefail", "-c", runtime], env={**os.environ, "HOME": str(home), "PATH": str(binary) + ":/usr/bin:/bin"}, capture_output=True)
        self.assertEqual(result.returncode, 47)


if __name__ == "__main__":
    unittest.main()
