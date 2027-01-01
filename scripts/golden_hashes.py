#!/usr/bin/env python3
"""Write or verify the SHA-256 manifest of golden PNG baselines.

Golden PNGs are local, untracked fixtures (``test/goldens/.gitignore``).  To
share their identity without committing binary images, only the manifest file
``test/goldens/SHA256SUMS`` is tracked.  CI regenerates the PNGs and compares
their hashes with that manifest.

Usage:
    python3 scripts/golden_hashes.py write   # update test/goldens/SHA256SUMS
    python3 scripts/golden_hashes.py check   # verify PNGs match the manifest
"""

from __future__ import annotations

import argparse
import hashlib
import sys
from pathlib import Path

DEFAULT_GOLDENS = Path("test/goldens")
DEFAULT_MANIFEST = DEFAULT_GOLDENS / "SHA256SUMS"
CHUNK_SIZE = 1024 * 1024


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(CHUNK_SIZE):
            digest.update(chunk)
    return digest.hexdigest()


def _png_files(goldens: Path) -> list[tuple[str, Path]]:
    if not goldens.is_dir():
        raise ValueError(f"goldens directory not found: {goldens}")
    files = sorted(
        (path.relative_to(goldens).as_posix(), path)
        for path in goldens.rglob("*.png")
        if path.is_file()
    )
    return files


def _build_manifest(goldens: Path) -> tuple[dict[str, str], str]:
    files = _png_files(goldens)
    if not files:
        raise ValueError(
            f"no golden PNGs in {goldens}; generate them with "
            "`flutter test --update-goldens` first"
        )
    entries = {relative: _sha256(path) for relative, path in files}
    text = "".join(f"{entries[relative]}  {relative}\n" for relative in entries)
    return entries, text


def _parse_manifest(manifest: Path) -> dict[str, str]:
    if not manifest.is_file():
        raise ValueError(
            f"manifest not found: {manifest}; run "
            "`python3 scripts/golden_hashes.py write`"
        )
    entries: dict[str, str] = {}
    for number, raw in enumerate(
        manifest.read_text(encoding="utf-8").splitlines(), start=1
    ):
        if not raw.strip():
            continue
        digest, separator, relative = raw.partition("  ")
        if (
            separator != "  "
            or len(digest) != 64
            or any(ch not in "0123456789abcdef" for ch in digest)
            or not relative
        ):
            raise ValueError(f"{manifest}:{number}: malformed SHA-256 line")
        if relative in entries:
            raise ValueError(f"{manifest}:{number}: duplicate path {relative!r}")
        entries[relative] = digest
    if not entries:
        raise ValueError(f"manifest is empty: {manifest}")
    return entries


def write_manifest(goldens: Path, manifest: Path) -> int:
    entries, text = _build_manifest(goldens)
    manifest.parent.mkdir(parents=True, exist_ok=True)
    with manifest.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)
    print(f"Wrote {len(entries)} SHA-256 entries to {manifest}")
    return 0


def check_manifest(goldens: Path, manifest: Path) -> int:
    expected = _parse_manifest(manifest)
    actual = {relative: _sha256(path) for relative, path in _png_files(goldens)}
    if not actual:
        print(
            f"ERROR: no golden PNGs in {goldens}; generate them with "
            "`flutter test --update-goldens` before checking.",
            file=sys.stderr,
        )
        return 1

    missing = sorted(expected.keys() - actual.keys())
    unexpected = sorted(actual.keys() - expected.keys())
    changed = sorted(
        relative
        for relative in expected.keys() & actual.keys()
        if expected[relative] != actual[relative]
    )

    def _show(label: str, paths: list[str]) -> None:
        if not paths:
            return
        print(f"{label} ({len(paths)}):", file=sys.stderr)
        for relative in paths[:25]:
            print(f"  {relative}", file=sys.stderr)
        if len(paths) > 25:
            print(f"  ... and {len(paths) - 25} more", file=sys.stderr)

    if missing or unexpected or changed:
        print(
            f"ERROR: golden PNGs do not match {manifest} "
            f"({len(actual)} files, {len(expected)} expected).",
            file=sys.stderr,
        )
        _show("Missing (in manifest, not generated)", missing)
        _show("Unexpected (generated, not in manifest)", unexpected)
        _show("Changed (SHA-256 differs)", changed)
        print(
            "If the visual change is intentional, regenerate the goldens and "
            "commit only the updated manifest:\n"
            "  flutter test --update-goldens <golden test files>\n"
            "  python3 scripts/golden_hashes.py write\n"
            "  git add test/goldens/SHA256SUMS",
            file=sys.stderr,
        )
        return 1

    print(f"OK: {len(actual)} golden PNGs match {manifest}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        choices=("write", "check"),
        help="write the manifest from local PNGs, or check local PNGs against it",
    )
    parser.add_argument(
        "--goldens",
        type=Path,
        default=DEFAULT_GOLDENS,
        help=f"golden PNG directory (default: {DEFAULT_GOLDENS})",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=DEFAULT_MANIFEST,
        help=f"manifest file (default: {DEFAULT_MANIFEST})",
    )
    args = parser.parse_args()
    try:
        if args.command == "write":
            return write_manifest(args.goldens, args.manifest)
        return check_manifest(args.goldens, args.manifest)
    except ValueError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
