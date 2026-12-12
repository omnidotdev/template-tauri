#!/usr/bin/env bash
# Generate the Android project and apply every native patch to it. Run it before
# any Android build that ships or gets tested: the launch smoke test
# (native-smoke.yml) and any store build use it, so the smoke test always runs
# the same native project that ships. Add product patches here, not in a
# workflow, so both paths pick them up
#
# Reads ANDROID_KEYSTORE_BASE64 / ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_ALIAS
# for release signing; unset leaves the build unsigned
set -euo pipefail
cd "$(dirname "$0")/.."

# tauri android init regenerates gen/android (gitignored) from scratch
bun tauri android init

# Init fills the launcher icons with Tauri's defaults, so regenerate them from
# the source icon when the project keeps one at the conventional path
if [ -f app-icon.png ]; then
  bun tauri icon app-icon.png
else
  echo "prepareAndroid: no app-icon.png, keeping the default launcher icons"
fi

# Background visibility + exact system-bar and keyboard insets; see the script
bun scripts/patchAndroidMainActivity.ts
bun scripts/patchAndroidSigning.ts
