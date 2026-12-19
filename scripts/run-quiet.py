#!/usr/bin/env python3
"""Run COMMAND [ARG ...] and summarize its output. Keep the raw log on failure.

Test passes count individual XCTest and Swift Testing pass lines. Warnings and
errors count matching diagnostic lines. The command's exit status decides PASS.
"""

import os
import re
import subprocess
import sys
import tempfile
import time
from collections import deque


ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(
    r"(?:^|[:\s])(?:(?P<warning>warning):|(?:fatal )?error:)|^\s*✘ Test .+ recorded an issue\b",
    re.IGNORECASE,
)
TEST_PASS = re.compile(r"^\s*(?:Test [Cc]ase '.+' passed\b|[✔✓]\s+Test (?!run with ).+ passed after\b)")
SCAN_LIMIT = 16 * 1024
DISPLAY_LIMIT = 240


def log_lines(log):
    while line := log.readline(SCAN_LIMIT):
        yield ANSI.sub("", line.rstrip("\r\n"))
        while len(line) == SCAN_LIMIT and not line.endswith("\n"):
            line = log.readline(SCAN_LIMIT)


def cleanup_log(path, *, retries=3, delay=0.05):
    for attempt in range(retries):
        try:
            os.unlink(path)
            return True
        except FileNotFoundError:
            return True
        except PermissionError:
            if attempt + 1 < retries and delay > 0:
                time.sleep(delay)
    return False


def report(log, status, elapsed):
    passes = warnings = errors = 0
    first_errors = []
    tail = deque(maxlen=12)
    for line in log_lines(log):
        if TEST_PASS.search(line):
            passes += 1
        if status:
            excerpt = line[:DISPLAY_LIMIT]
            if len(line) > DISPLAY_LIMIT:
                excerpt += "…"
            excerpt = "".join(c if c.isprintable() else " " for c in excerpt)
            tail.append(excerpt)
        diagnostic = DIAGNOSTIC.search(line)
        if diagnostic:
            if diagnostic.lastgroup == "warning":
                warnings += 1
            else:
                errors += 1
                if status and len(first_errors) < 6:
                    first_errors.append(tail[-1])

    result = f"FAIL (exit {status})" if status else "PASS"
    print(f"{result} | {elapsed:.2f}s | test passes={passes} | warnings={warnings} | errors={errors}")
    if status:
        if first_errors:
            print("First errors:", *first_errors, sep="\n")
        if tail:
            print("Tail:", *tail, sep="\n")
        print(f"Full log: {log.name}")


def main(command):
    if command[:1] == ["--"]:
        command = command[1:]
    elif command in (["-h"], ["--help"]):
        print(__doc__)
        return 0
    if not command:
        print("Usage: run-quiet.py [--] COMMAND [ARG ...]", file=sys.stderr)
        return 2

    started = time.monotonic()
    with tempfile.NamedTemporaryFile(mode="w+", encoding="utf-8", errors="replace",
                                     prefix="run-quiet-", suffix=".log", delete=False) as log:
        try:
            status = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT).returncode
        except KeyboardInterrupt:
            status = 130
        except OSError as exc:
            detail = f"{command[0]}: {exc}" if exc.filename is None else str(exc)
            print(f"error: {detail}", file=log)
            status = 127 if isinstance(exc, FileNotFoundError) else 126
        if status < 0:
            status = 128 - status
        elapsed = time.monotonic() - started
        log.seek(0)
        report(log, status, elapsed)
    if status == 0:
        cleanup_log(log.name)
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
