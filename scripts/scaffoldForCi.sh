#!/usr/bin/env bash
# Make a raw template checkout buildable in CI. Shared by the Test workflow and
# the native launch smoke test
#
# A raw template checkout carries double-brace name placeholders (an invalid
# Cargo package name) and ships no icons, so this substitutes a throwaway name
# and generates icons to build the crate. Both halves are guarded so a generated
# project, which has a real valid name and real icons, skips them: the rename
# runs only while placeholders remain, so it never rewrites a real crate name
# once the name has been filled in (a global name replace that also touches this
# script would otherwise turn the substitution into s/<realname>/test_app/g and
# corrupt the manifest), and icons are generated only when absent
#
# Portable across the Linux and macOS runners: perl instead of GNU/BSD sed, and
# python3 instead of ImageMagick for the placeholder icon
set -euo pipefail
cd "$(dirname "$0")/.."

if grep -q '{{' src-tauri/Cargo.toml; then
  perl -pi -e '
    s/\{\{project-name-snake\}\}/test_app/g;
    s/\{\{project-name\}\}/test-app/g;
    s/\{\{description\}\}/Test app/g;
  ' src-tauri/Cargo.toml src-tauri/src/main.rs src-tauri/src/lib.rs src-tauri/tauri.conf.json
  echo "scaffoldForCi: filled template placeholders with a throwaway name"
fi

if [ ! -f src-tauri/icons/icon.ico ]; then
  source_png="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/icon-source.png"
  # Solid 1024x1024 RGBA square, enough for `tauri icon` to derive every size
  python3 - "$source_png" <<'PY'
import struct, sys, zlib

size = 1024
row = b"\x00" + bytes((0x4F, 0x46, 0xE5, 0xFF)) * size
raw = zlib.compress(row * size)

def chunk(kind, data):
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )

with open(sys.argv[1], "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n")
    f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)))
    f.write(chunk(b"IDAT", raw))
    f.write(chunk(b"IEND", b""))
PY
  bun tauri icon "$source_png" -o src-tauri/icons
  echo "scaffoldForCi: generated placeholder icons"
fi
