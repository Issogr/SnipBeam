#!/usr/bin/env python3
"""Generate the Homebrew cask from a published app ZIP. Offline; does not publish."""

import argparse
import hashlib
from pathlib import Path
import plistlib
import re
import zipfile


def render_cask(cask, tag, archive):
    if not re.fullmatch(r"update-[0-9a-f]{40}", tag):
        raise ValueError("Expected a commit-based release tag: update-<40 lowercase hex digits>.")
    with zipfile.ZipFile(archive) as package:
        info = plistlib.loads(package.read("SnipBeam.app/Contents/Info.plist"))
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version) or not re.fullmatch(r"[1-9][0-9]*", build):
        raise ValueError("Expected numeric app and build versions.")
    if info["CFBundleIdentifier"] != "com.example.SnipBeam":
        raise ValueError("Archive is not a SnipBeam app.")
    checksum = hashlib.sha256(Path(archive).read_bytes()).hexdigest()
    url = f"https://github.com/Issogr/SnipBeam/releases/download/{tag}/SnipBeam-macos-arm64.zip"
    for field, value in [("version", f"{version},{build}"), ("sha256", checksum), ("url", url)]:
        cask, count = re.subn(rf'^(  {field} +)"[^"\n]*"(?=[ \t]*(?:#|$))',
                              rf'\g<1>"{value}"', cask, flags=re.MULTILINE)
        if count != 1:
            raise ValueError(f"Expected exactly one {field} field in the cask.")
    return cask


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    cask = Path(__file__).resolve().parent.parent / "Casks" / "snipbeam.rb"
    cask.write_text(render_cask(cask.read_text(encoding="utf-8"), args.tag, args.archive), encoding="utf-8")
