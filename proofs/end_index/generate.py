#!/usr/bin/env python3
"""Extract the production helper verbatim into a dependency-free Rust fixture."""

import argparse
import hashlib
import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "vercode/src/lib.rs"


def extract(source: bytes, pattern: bytes, name: str) -> bytes:
    matches = list(re.finditer(pattern, source, re.MULTILINE))
    if len(matches) != 1:
        raise ValueError(f"expected exactly one {name} definition, found {len(matches)}")
    return matches[0].group()


def generate(destination: Path) -> None:
    source = SOURCE.read_bytes()
    error = extract(
        source,
        rb"^#\[derive\([^\n]+\)\]\npub struct InvalidEncoding;\n",
        "InvalidEncoding",
    )
    helper = extract(
        source,
        rb"^fn end_index\([^\n]+\) -> Result<usize, InvalidEncoding> \{\n"
        rb"(?:[ \t][^\n]*\n|\n)*\}\n",
        "end_index",
    )
    fixture = b"#![allow(dead_code)]\n\n" + error + b"\n" + helper
    destination.mkdir(parents=True, exist_ok=True)
    (destination / "lib.rs").write_bytes(fixture)
    (destination / "source-link.json").write_text(
        json.dumps(
            {
                "source": str(SOURCE.relative_to(ROOT)),
                "source_sha256": hashlib.sha256(source).hexdigest(),
                "fixture_sha256": hashlib.sha256(fixture).hexdigest(),
                "end_index_sha256": hashlib.sha256(helper).hexdigest(),
                "invalid_encoding_sha256": hashlib.sha256(error).hexdigest(),
            },
            indent=2,
        )
        + "\n"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / "target/anneal/end_index",
    )
    generate(parser.parse_args().output)
