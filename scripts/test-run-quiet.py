import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).with_name("run-quiet.py")


def load_run_quiet():
    spec = importlib.util.spec_from_file_location("run_quiet", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_test_scripts():
    script = Path(__file__).with_name("test_scripts.py")
    spec = importlib.util.spec_from_file_location("test_scripts_under_test", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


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

    def test_crlf_lines_do_not_leave_trailing_spaces(self):
        mod = load_run_quiet()
        stream = io.StringIO("\x1b[31mfatal error:\x1b[0m crlf boom\r\nok line\r\n")
        self.assertEqual(list(mod.log_lines(stream)), ["fatal error: crlf boom", "ok line"])

        stream.seek(0)
        captured = io.StringIO()
        stream.name = str(self.directory / "sample.log")
        with patch("sys.stdout", captured):
            mod.report(stream, 1, 0.25)
        output = captured.getvalue()
        self.assertIn("First errors:\nfatal error: crlf boom\n", output)
        self.assertIn("Tail:\nfatal error: crlf boom\nok line\n", output)
        self.assertNotIn("crlf boom \n", output)
        self.assertNotIn("ok line \n", output)

    def test_transient_and_persistent_permission_error_on_log_unlink(self):
        mod = load_run_quiet()
        target = self.directory / "transient.log"
        target.write_text("ok\n", encoding="utf-8")

        real_unlink = os.unlink
        attempts = {"count": 0}

        def flaky_unlink(path):
            attempts["count"] += 1
            if attempts["count"] == 1:
                raise PermissionError("temporarily locked")
            return real_unlink(path)

        with patch.object(mod.os, "unlink", side_effect=flaky_unlink), patch.object(mod.time, "sleep"):
            removed = mod.cleanup_log(str(target), retries=3, delay=0.01)
        self.assertTrue(removed)
        self.assertEqual(attempts["count"], 2)
        self.assertFalse(target.exists())

        # Persistent PermissionError after a passing command must not crash main() or change exit code 0.
        captured = io.StringIO()
        with (
            patch.object(mod.tempfile, "tempdir", str(self.directory)),
            patch.object(mod.os, "unlink", side_effect=PermissionError("locked")),
            patch.object(mod.time, "sleep"),
            patch("sys.stdout", captured),
        ):
            status = mod.main([sys.executable, "-c", "print('ok')"])
        self.assertEqual(status, 0)
        self.assertRegex(captured.getvalue(), r"\APASS \| \d+\.\d+s \| test passes=0 \| warnings=0 \| errors=0\n\Z")

    def test_test_scripts_discovers_hyphen_and_underscore_modules_without_recursion(self):
        mod = load_test_scripts()
        discovered = [path.name for path in mod.discover_test_scripts()]
        self.assertIn("test-prepare-icons.py", discovered)
        self.assertIn("test_build_ota_artifacts.py", discovered)
        self.assertNotIn("test_scripts.py", discovered)

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for filename in ("test-alpha.py", "test_beta.py", "test_scripts.py", "helper.py"):
                (root / filename).write_text("", encoding="utf-8")
            self.assertEqual(
                [path.name for path in mod.discover_test_scripts(root)],
                ["test-alpha.py", "test_beta.py"],
            )


if __name__ == "__main__":
    unittest.main()
