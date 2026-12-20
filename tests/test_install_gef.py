import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "bin" / "install-gef.sh"
PINNED_SHA256 = "12881b1d42fb490ca72896099daf5c128c7c7382be0779c8f8f7db3a9161ab6f"


class InstallGefTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="gef test ")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / "home with space"
        self.home.mkdir()
        self.source = self.root / "source"
        self.source.mkdir()
        self.gef = self.source / "gef.py"
        self.gef.write_text("# fixed test GEF payload\n")
        self.script = self.root / "install-gef.sh"
        contents = SCRIPT.read_text().replace(
            PINNED_SHA256, hashlib.sha256(self.gef.read_bytes()).hexdigest()
        )
        self.script.write_text(contents)
        self.script.chmod(0o755)
        self.env = os.environ.copy()
        self.env["HOME"] = str(self.home)

    def run_installer(self, *args):
        return subprocess.run(
            [str(self.script), *map(str, args)],
            env=self.env,
            text=True,
            capture_output=True,
        )

    def test_offline_installs_opt_in_launcher_without_touching_gdbinit(self):
        gdbinit = self.home / ".gdbinit"
        gdbinit.write_text("set pagination off\n")
        result = self.run_installer(self.source, "true")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(gdbinit.read_text(), "set pagination off\n")
        self.assertEqual(
            (self.home / ".local/share/gef/gef.py").read_bytes(), self.gef.read_bytes()
        )

        fake_bin = self.root / "fake-bin"
        fake_bin.mkdir()
        fake_gdb = fake_bin / "gdb"
        fake_gdb.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$GDB_ARGS_FILE"\n')
        fake_gdb.chmod(0o755)
        args_file = self.root / "gdb-args"
        env = dict(
            self.env,
            PATH=f"{fake_bin}:{self.env['PATH']}",
            GDB_ARGS_FILE=str(args_file),
        )
        launcher = self.home / ".local/bin/gdb-gef"
        subprocess.run([str(launcher), "--batch", "test program"], env=env, check=True)
        self.assertEqual(
            args_file.read_text().splitlines(),
            [
                "--nx",
                "--quiet",
                "-ex",
                f"source {self.home}/.local/share/gef/gef.py",
                "--batch",
                "test program",
            ],
        )

    def test_bad_checksum_preserves_previous_install(self):
        installed = self.home / ".local/share/gef/gef.py"
        installed.parent.mkdir(parents=True)
        installed.write_text("previous\n")
        self.gef.write_text("unexpected payload\n")
        result = self.run_installer(self.source, "true")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("checksum mismatch", result.stderr)
        self.assertEqual(installed.read_text(), "previous\n")
        self.assertFalse((self.home / ".local/bin/gdb-gef").exists())

    def test_requires_valid_arguments_and_offline_file(self):
        self.assertEqual(self.run_installer(self.source, "maybe").returncode, 2)
        self.gef.unlink()
        result = self.run_installer(self.source, "true")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing offline GEF source", result.stderr)
        self.assertFalse((self.home / ".local").exists())


if __name__ == "__main__":
    unittest.main()
