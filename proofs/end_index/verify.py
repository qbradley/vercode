#!/usr/bin/env python3
"""Regenerate the source-linked fixture and require an untainted Anneal proof."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

import generate


def main() -> int:
    directory = generate.ROOT / "target/anneal/end_index"
    receipt = directory / "receipt.json"
    receipt.unlink(missing_ok=True)
    generate.generate(directory)
    link = json.loads((directory / "source-link.json").read_text())

    completed = subprocess.run(
        [
            "cargo",
            "anneal",
            "verify",
            "--request",
            str(Path(__file__).with_name("request.json").resolve()),
            "--receipt-out",
            str(receipt),
            "--artifacts",
            str(generate.ROOT / "target/anneal/end_index_artifacts"),
            "--overwrite-artifacts",
            "--lean-memory-mb",
            "4096",
            *sys.argv[1:],
        ],
        cwd=generate.ROOT,
        check=False,
    )
    if completed.returncode:
        return completed.returncode

    result = json.loads(receipt.read_text())
    if result["status"] != "selected_unit_verified" or result["taint_reasons"]:
        print("Anneal did not produce an untainted selected-unit proof.", file=sys.stderr)
        return 1
    if (
        hashlib.sha256(generate.SOURCE.read_bytes()).hexdigest() != link["source_sha256"]
        or hashlib.sha256((directory / "lib.rs").read_bytes()).hexdigest()
        != link["fixture_sha256"]
    ):
        receipt.unlink()
        print("Source changed during verification; rerun the proof.", file=sys.stderr)
        return 1
    print(f"Verified source link: {link['source']} ({link['source_sha256']})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
