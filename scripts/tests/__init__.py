"""Let unittest discovery load the repository's hyphenated test scripts."""

from importlib import import_module
from pathlib import Path


def load_tests(loader, suite, pattern):
    scripts = Path(__file__).resolve().parent.parent
    for path in sorted(scripts.glob("test-*.py")):
        if path.match(pattern or "test*.py"):
            suite.addTests(loader.loadTestsFromModule(import_module(path.stem)))
    return suite
