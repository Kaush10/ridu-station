import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class GenerateProjectTests(unittest.TestCase):
    def test_check_detects_plist_drift_without_writing(self):
        generator = Path(__file__).with_name('generate-project.py')
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root / 'scripts'
            scripts.mkdir()
            command = [sys.executable, str(shutil.copy(generator, scripts))]
            subprocess.run(command, check=True, capture_output=True)
            subprocess.run([*command, '--check'], check=True, capture_output=True)

            path = root / 'Apps/RiduStation/Info.plist'
            plist = plistlib.loads(path.read_bytes())
            self.assertIs(plist['ITSAppUsesNonExemptEncryption'], False)
            plist['ITSAppUsesNonExemptEncryption'] = True
            modified = plistlib.dumps(plist)
            path.write_bytes(modified)

            result = subprocess.run([*command, '--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1, f'Edited plist accepted: {result.stdout}')
            self.assertIn('Apps/RiduStation/Info.plist', result.stderr)
            self.assertEqual(path.read_bytes(), modified)


if __name__ == '__main__':
    unittest.main()
