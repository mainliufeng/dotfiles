#!/usr/bin/env python3
"""Read the exact kit archive layout without honoring links or archive paths."""
import hashlib
import re
import shutil
import sys
import tarfile
from pathlib import Path, PurePosixPath

source, work = (Path(path) for path in sys.argv[1:])
archive = source / "omarchy-kit.tar.gz"
manifest = (source / "SHA256SUMS").read_text(encoding="ascii")
expected = re.fullmatch(r"([a-f0-9]{64}) [ *]omarchy-kit\.tar\.gz\n?", manifest)
if not expected:
    raise SystemExit("Invalid Omarchy kit checksum manifest.")
with archive.open("rb") as inp:
    if archive.stat().st_size > 1024**3 or hashlib.file_digest(inp, "sha256").hexdigest() != expected[1]:
        raise SystemExit("Omarchy kit archive checksum or size failed.")

out = work / "staged-kit"
out.mkdir(mode=0o700)
names = set()
total = 0
with tarfile.open(archive, "r:gz") as kit:
    for entry in kit:
        path = PurePosixPath(entry.name)
        if path.is_absolute() or ".." in path.parts:
            raise SystemExit("Unsafe archive path in Omarchy kit.")
        parts = path.parts
        if parts[:1] == ("omarchy-kit",):
            parts = parts[1:]
        if entry.isdir():
            continue
        if not entry.isfile():
            raise SystemExit("Only regular files are permitted in the Omarchy kit.")
        name = "/".join(parts)
        allowed = (
            name in {"BASELINE.txt", "README.txt", "EXTRAS.sha256", "packages/SHA256SUMS", "trust/archlinuxcn-bootstrap.asc"}
            or re.fullmatch(r"packages/[A-Za-z0-9@+_.:-]+\.pkg\.tar\.zst(?:\.sig)?", name)
            or name in {"clash-data/Country.mmdb", "clash-data/geoip.dat", "clash-data/geosite.dat"}
        )
        if not allowed or name in names:
            raise SystemExit("Unexpected or duplicate file in the Omarchy kit.")
        total += entry.size
        if total > 1024**3 or len(names) >= 2000:
            raise SystemExit("Omarchy kit exceeds the extraction limits.")
        names.add(name)
        dest = out / name
        dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with kit.extractfile(entry) as src, dest.open("xb") as target:
            shutil.copyfileobj(src, target)
print(out)
