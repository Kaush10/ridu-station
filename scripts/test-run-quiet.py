import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("run-quiet.py")


class RunQuietTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)

    def run_quiet(self, *args):
        temp_dir = str(self.directory)
        return subprocess.run(
            [sys.executable, SCRIPT, *args], cwd=self.directory, capture_output=True,
            text=True, env={**os.environ, "TMPDIR": temp_dir, "TEMP": temp_dir, "TMP": temp_dir},
        )

    def test_success_summarizes_both_streams_and_removes_log(self):
        output = (
            "Test Case '-[Suite testOne]' passed (0.001 seconds).\n"
            "Test case 'Suite.testTwo()' passed on 'Mac' (0.002 seconds)\n"
            "✔ Test three() passed after 0.001 seconds.\n"
            "✔ Test run with 1 test passed after 0.002 seconds.\n"
            "Executed 2 tests, with 0 failures\n"
            "File.swift:1: warning: example\n"
        )
        result = self.run_quiet(
            "--", sys.executable, "-c",
            "import sys; print(sys.argv[1]); print('error: example', file=sys.stderr)", output,
        )
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stderr, "")
        self.assertRegex(result.stdout, r"\APASS \| \d+\.\d+s \| test passes=3 \| warnings=1 \| errors=1\n\Z")
        self.assertEqual(list(self.directory.iterdir()), [])

    def test_failure_keeps_exact_bytes_and_bounds_report(self):
        issue = "✘ Test readsCatalog() recorded an issue at CatalogTests.swift:8:1"
        raw = (b"\x1b[31mfatal error:\x1b[0m first\n" + issue.encode() + b"\n" + b"x" * 2_000_000 + b"\n"
               + b"error: another\n" * 1000 + b"invalid byte: \xff\n" + b"z" * 1000)
        source = self.directory / "input with spaces"
        source.write_bytes(raw)
        program = "import sys, pathlib; sys.stderr.buffer.write(pathlib.Path(sys.argv[1]).read_bytes()); sys.exit(37)"
        result = self.run_quiet(sys.executable, "-c", program, str(source))
        self.assertEqual(result.returncode, 37)
        self.assertIn(f"errors=1002\nFirst errors:\nfatal error: first\n{issue}\n", result.stdout)
        self.assertIn("Tail:\n", result.stdout)
        self.assertIn("invalid byte: �", result.stdout)
        self.assertIn("z" * 32, result.stdout)
        self.assertLess(len(result.stdout), 6000)
        path = Path(result.stdout.splitlines()[-1].removeprefix("Full log: "))
        self.assertEqual(path.read_bytes(), raw)
        if os.name == "posix":
            self.assertEqual(path.stat().st_mode & 0o077, 0)

    @unittest.skipUnless(os.name == "posix", "requires POSIX signal exit status")
    def test_signal_uses_shell_exit_status(self):
        result = self.run_quiet(sys.executable, "-c", "import os, signal; os.kill(os.getpid(), signal.SIGTERM)")
        self.assertEqual(result.returncode, 143)
        self.assertIn("FAIL (exit 143)", result.stdout)

    def test_missing_command(self):
        result = self.run_quiet("./no-such-command")
        self.assertEqual(result.returncode, 127)
        self.assertIn("no-such-command", result.stdout)


if __name__ == "__main__":
    unittest.main()
