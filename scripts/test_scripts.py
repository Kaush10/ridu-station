"""Expose the directly runnable test scripts to unittest discovery."""

import importlib
import sys
import unittest
from pathlib import Path


def discover_test_scripts(scripts_dir=None):
    directory = Path(scripts_dir) if scripts_dir is not None else Path(__file__).resolve().parent
    self_name = Path(__file__).name
    scripts = {
        script
        for glob_pattern in ("test-*.py", "test_*.py")
        for script in directory.glob(glob_pattern)
        if script.is_file() and script.name != self_name
    }
    return sorted(scripts, key=lambda script: script.name)


def load_tests(loader, tests, pattern):
    scripts_dir = Path(__file__).resolve().parent
    if str(scripts_dir) not in sys.path:
        sys.path.insert(0, str(scripts_dir))
    for script in discover_test_scripts(scripts_dir):
        tests.addTests(loader.loadTestsFromModule(importlib.import_module(script.stem)))
    return tests


if __name__ == "__main__":
    unittest.main()
