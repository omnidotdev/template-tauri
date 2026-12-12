#!/usr/bin/env bash
# Generate the iOS Xcode project and apply every native patch to it. Run it
# before any iOS build that ships or gets tested: the launch smoke test
# (native-smoke.yml) and any store build use it, so the smoke test always runs
# the same native project that ships. Add product patches here, not in a
# workflow, so both paths pick them up
#
# macOS only
set -euo pipefail
cd "$(dirname "$0")/.."

# tauri ios init regenerates gen/apple (gitignored) from scratch
bun tauri ios init

# Init fills the AppIcon set with Tauri's defaults, so regenerate it from the
# source icon when the project keeps one at the conventional path
if [ -f app-icon.png ]; then
  bun tauri icon app-icon.png
else
  echo "prepareIos: no app-icon.png, keeping the default app icon"
fi
