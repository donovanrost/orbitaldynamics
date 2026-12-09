"""Run with python test_extract.py /path/to/v2.0.1/t_erfa_c.c."""
import json
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "erfa"
EXTRACT = runpy.run_path(str(ROOT / "extract.py"))["extract"]
SOURCE = Path(sys.argv.pop(1)).read_text()


class ExtractionTest(unittest.TestCase):
    def test_published_cases_are_reproducible(self):
        self.assertEqual(EXTRACT(SOURCE), json.loads((ROOT / "cases.json").read_bytes()))

    def test_missing_or_duplicate_label_fails(self):
        line = next(s for s in SOURCE.splitlines() if '"eraGmst82", "", status' in s)
        for replacement in ["", line + "\n" + line]:
            with self.assertRaisesRegex(ValueError, "gmst82/"):
                EXTRACT(SOURCE.replace(line, replacement))

    def test_modified_source_is_rejected_before_extraction(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "t_erfa_c.c"
            path.write_text(SOURCE + "\n")
            result = subprocess.run([sys.executable, ROOT / "extract.py", path],
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("SHA-256 mismatch", result.stderr)


if __name__ == "__main__":
    unittest.main()
