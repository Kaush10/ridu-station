"""Include the repository's hyphenated test scripts in unittest discovery."""

from fnmatch import fnmatch
from pathlib import Path


def load_tests(loader, suite, pattern):
    for script in sorted(Path(__file__).resolve().parents[1].glob("test-*.py")):
        if fnmatch(script.name, pattern or "test*.py"):
            suite.addTests(loader.loadTestsFromName(script.stem))
    return suite
