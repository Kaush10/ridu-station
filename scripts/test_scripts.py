"""Expose the directly runnable test scripts to unittest discovery."""

import importlib
from pathlib import Path


def load_tests(loader, tests, pattern):
    for script in sorted(Path(__file__).parent.glob("test-*.py")):
        tests.addTests(loader.loadTestsFromModule(importlib.import_module(script.stem)))
    return tests
