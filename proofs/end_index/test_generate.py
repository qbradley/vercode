import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import generate


class SourceLinkTests(unittest.TestCase):
    def test_fixture_tracks_the_actual_body(self):
        source = generate.SOURCE.read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source_path = root / "lib.rs"
            destination = root / "fixture"
            with patch.multiple(generate, ROOT=root, SOURCE=source_path):
                source_path.write_bytes(source)
                generate.generate(destination)
                original = (destination / "lib.rs").read_bytes()

                changed = source.replace(b"if end > buf_len {", b"if end >= buf_len {")
                self.assertNotEqual(source, changed)
                source_path.write_bytes(changed)
                generate.generate(destination)
                fixture = (destination / "lib.rs").read_bytes()
                self.assertEqual(
                    fixture,
                    original.replace(b"if end > buf_len {", b"if end >= buf_len {"),
                )
                link = json.loads((destination / "source-link.json").read_text())
                self.assertEqual(link["source_sha256"], hashlib.sha256(changed).hexdigest())
                self.assertEqual(link["fixture_sha256"], hashlib.sha256(fixture).hexdigest())

    def test_missing_or_ambiguous_helpers_fail_without_emitting_a_fixture(self):
        source = generate.SOURCE.read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source_path = root / "lib.rs"
            destination = root / "fixture"
            with patch.multiple(generate, ROOT=root, SOURCE=source_path):
                source_path.write_bytes(source.replace(b"fn end_index(", b"fn renamed("))
                with self.assertRaisesRegex(ValueError, "end_index definition, found 0"):
                    generate.generate(destination)
                self.assertFalse(destination.exists())

                source_path.write_bytes(source + source)
                with self.assertRaisesRegex(ValueError, "InvalidEncoding definition, found 2"):
                    generate.generate(destination)
                self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
