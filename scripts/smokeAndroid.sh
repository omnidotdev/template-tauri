#!/usr/bin/env bash
# Launch smoke test for the Android app on a running emulator. Fails when the
# app dies at cold launch, on resume from the background, or on a kill and
# relaunch. Writes screenshots and the crash log to $SMOKE_OUT (default
# smoke-android/) for upload as a CI artifact
#
# Usage (emulator already booted): scripts/smokeAndroid.sh path/to/app.apk
# The package name is read from the APK; set SMOKE_PACKAGE to override it
set -euo pipefail

APK="${1:?usage: smokeAndroid.sh path/to/app.apk}"
OUT="${SMOKE_OUT:-smoke-android}"
mkdir -p "$OUT"

# Read the package name from the APK with the newest SDK build-tools aapt2
package_from_apk() {
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" aapt2
  [ -n "$sdk" ] || return 1
  aapt2="$(find "$sdk/build-tools" -maxdepth 2 -name aapt2 -type f 2>/dev/null | sort -V | tail -1)"
  [ -n "$aapt2" ] || return 1
  "$aapt2" dump packagename "$APK"
}
PACKAGE="${SMOKE_PACKAGE:-$(package_from_apk || true)}"
if [ -z "$PACKAGE" ]; then
  echo "::error::could not read the package name from $APK; set SMOKE_PACKAGE"
  exit 1
fi
echo "Package: $PACKAGE"

adb wait-for-device
adb uninstall "$PACKAGE" >/dev/null 2>&1 || true
adb install -r "$APK"
adb logcat -c
adb logcat -b crash -c || true

# Fail unless the app process is still running after $2 seconds with no crash
# of it in the crash buffer (other emulator processes may crash on their own)
expect_alive() {
  local stage="$1" wait="$2"
  sleep "$wait"
  adb exec-out screencap -p >"$OUT/$stage.png" 2>/dev/null || true
  local crashes
  crashes="$(adb logcat -d -b crash 2>/dev/null | grep -F -A40 "$PACKAGE" || true)"
  if ! adb shell pidof "$PACKAGE" >/dev/null || [ -n "$crashes" ]; then
    echo "::error::$PACKAGE crashed during '$stage'"
    adb logcat -d >"$OUT/$stage.logcat" 2>&1 || true
    echo "$crashes"
    grep -E "AndroidRuntime|FATAL|Fatal signal|DEBUG|RustStdoutStderr|Tauri" \
      "$OUT/$stage.logcat" | tail -n 120 || true
    exit 1
  fi
  echo "ok: $stage (alive after ${wait}s)"
}

launch() {
  adb shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null
}

# 1. Cold launch, long enough for the web app to boot and run its startup work
launch
expect_alive "cold-launch" 45

# 2. Background it (work keyed on the page going hidden runs here), then come
# back
adb shell input keyevent KEYCODE_HOME
sleep 10
launch
expect_alive "resume" 15

# 3. Kill and relaunch, which loads whatever the first runs left behind
adb shell am force-stop "$PACKAGE"
sleep 2
launch
expect_alive "relaunch" 30

echo "Android launch smoke test passed"
