"""Offline integration checks for the engineering-skills installer step."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
INSTALL = ROOT / "install.sh"


class EngineeringInstallTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.source = self.root / "source"
        self.source.mkdir()
        self.git("init", "-q", str(self.source))
        self.git("-C", str(self.source), "symbolic-ref", "HEAD", "refs/heads/main")
        self.git("-C", str(self.source), "config", "user.name", "Fixture")
        self.git("-C", str(self.source), "config", "user.email", "fixture@example.invalid")
        scripts = self.source / "scripts"
        scripts.mkdir()
        (scripts / "install.py").write_text("# fixture only\n")
        (scripts / "install-code-search.sh").touch()
        (self.source / "install.sh").write_text(
            'test "$1" = --checkout && test "$2" = "$ENGINEERING_SKILLS_DIR" || exit 2\n'
            'if [ "$3" = --code-search ]; then test "$4" = offline || exit 3; fi\n'
            'echo "$3" >> "$CAPTURE"\n'
        )
        self.git("-C", str(self.source), "add", "scripts", "install.sh")
        self.git("-C", str(self.source), "commit", "-qm", "first")
        self.sha_one = self.git("-C", str(self.source), "rev-parse", "HEAD").stdout.strip()
        self.git("-C", str(self.source), "tag", "v1")
        (self.source / "version.txt").write_text("two\n")
        self.git("-C", str(self.source), "add", "version.txt")
        self.git("-C", str(self.source), "commit", "-qm", "second")
        self.sha_two = self.git("-C", str(self.source), "rev-parse", "HEAD").stdout.strip()
        self.git("-C", str(self.source), "tag", "v2")
        self.remote = self.root / "remote.git"
        self.git("clone", "-q", "--bare", str(self.source), str(self.remote))
        self.checkout = self.root / "installed"
        self.capture = self.root / "calls.txt"
        config = json.loads((ROOT / "install-config.json").read_text())
        config["steps"] = {"skills": True}
        self.config = self.root / "config.json"
        self.config.write_text(json.dumps(config))

    def git(self, *args):
        return subprocess.run(
            ["git", *args], capture_output=True, text=True, check=True, timeout=15
        )

    def install(self, ref, *, url=None, step="skills"):
        env = dict(
            os.environ,
            HOME=str(self.home),
            OFFLINE_MODE="true",
            INSTALL_CODE_SEARCH="true",
            ENGINEERING_SKILLS_DIR=str(self.checkout),
            ENGINEERING_SKILLS_URL=str(url or self.remote),
            ENGINEERING_SKILLS_REF=ref,
            GIT_ALLOW_PROTOCOL="file",
            GIT_CONFIG_GLOBAL=os.devnull,
            CAPTURE=str(self.capture),
        )
        return subprocess.run(
            ["bash", str(INSTALL), "--config", str(self.config), "--step", step],
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def assert_calls(self, count):
        lines = self.capture.read_text().splitlines() if self.capture.exists() else []
        expected = ["--workstation"]
        self.assertEqual(lines, expected * count)

    def test_fresh_full_sha_and_idempotent_rerun(self):
        for count in (1, 2):
            with self.subTest(run=count):
                result = self.install(self.sha_one)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.git("-C", str(self.checkout), "rev-parse", "HEAD").stdout.strip(), self.sha_one)
                self.assert_calls(count)
        self.assertEqual(self.git("-C", str(self.checkout), "status", "--porcelain").stdout, "")

    @unittest.skipUnless(os.uname().machine == "x86_64", "x86_64 bundle")
    def test_search_uses_checkout_offline_without_reinstalling_skills(self):
        self.assertEqual(self.install("v1").returncode, 0)
        result = self.install("v1", step="code-search")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.capture.read_text().splitlines(), ["--workstation", "--code-search"])

    def test_tag_switches_clean_checkout(self):
        first = self.install("v1")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(self.git("-C", str(self.checkout), "rev-parse", "HEAD").stdout.strip(), self.sha_one)
        second = self.install("v2")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(self.git("-C", str(self.checkout), "rev-parse", "HEAD").stdout.strip(), self.sha_two)
        self.assert_calls(2)

    def test_missing_offline_source_fails_without_running_scripts(self):
        result = self.install(self.sha_one, url=self.root / "missing.git")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.checkout / ".git").exists())
        self.assert_calls(0)

    def test_dirty_checkout_refuses_switch(self):
        first = self.install("v1")
        self.assertEqual(first.returncode, 0, first.stderr)
        script = self.checkout / "scripts/install.py"
        script.write_text(script.read_text() + "# local change\n")
        second = self.install("v2")
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(self.git("-C", str(self.checkout), "rev-parse", "HEAD").stdout.strip(), self.sha_one)
        self.assertTrue(script.read_text().endswith("# local change\n"))
        self.assert_calls(1)


if __name__ == "__main__":
    unittest.main()
