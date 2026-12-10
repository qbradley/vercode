import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import generate
import verify


class VerificationTests(unittest.TestCase):
    def test_failed_run_cannot_leave_a_previous_success_receipt(self):
        source = generate.SOURCE.read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source_path = root / "lib.rs"
            source_path.write_bytes(source)
            receipt = root / "target/anneal/end_index/receipt.json"
            receipt.parent.mkdir(parents=True)
            receipt.write_text('{"status": "selected_unit_verified", "taint_reasons": []}')
            with (
                patch.multiple(generate, ROOT=root, SOURCE=source_path),
                patch.object(verify.sys, "argv", ["verify.py"]),
                patch.object(
                    verify.subprocess,
                    "run",
                    return_value=subprocess.CompletedProcess([], 1),
                ),
            ):
                self.assertEqual(verify.main(), 1)
            self.assertFalse(receipt.exists())

    def test_source_edit_during_verification_invalidates_success(self):
        source = generate.SOURCE.read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source_path = root / "lib.rs"
            source_path.write_bytes(source)
            receipt = root / "target/anneal/end_index/receipt.json"

            def finish_verification(*args, **kwargs):
                receipt.write_text(
                    json.dumps({"status": "selected_unit_verified", "taint_reasons": []})
                )
                source_path.write_bytes(source + b"\n")
                return subprocess.CompletedProcess([], 0)

            with (
                patch.multiple(generate, ROOT=root, SOURCE=source_path),
                patch.object(verify.sys, "argv", ["verify.py"]),
                patch.object(verify.subprocess, "run", side_effect=finish_verification),
                contextlib.redirect_stderr(io.StringIO()),
            ):
                self.assertEqual(verify.main(), 1)
            self.assertFalse(receipt.exists())


if __name__ == "__main__":
    unittest.main()
