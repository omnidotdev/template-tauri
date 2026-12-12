#!/usr/bin/env bash
# Launch smoke test for the iOS app on a fresh simulator. Fails when the app
# dies at cold launch, on resume from the background, or on a kill and
# relaunch. Writes screenshots and any crash reports to $SMOKE_OUT (default
# smoke-ios/) for upload as a CI artifact
#
# Usage (macOS): scripts/smokeIos.sh path/to/App.app
set -euo pipefail

APP="${1:?usage: smokeIos.sh path/to/App.app}"
OUT="${SMOKE_OUT:-smoke-ios}"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
EXE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"
REPORTS="$HOME/Library/Logs/DiagnosticReports"
mkdir -p "$OUT" "$REPORTS"
# Absolute, since simctl resolves the --stdout/--stderr paths itself
OUT="$(cd "$OUT" && pwd)"
# Reports and logs newer than this belong to this run
touch "$OUT/.start"

# Static check: with Firebase bundled, the binary must carry the GoogleUtilities
# NSData category Firebase calls at launch. If the linker drops it, the app
# aborts on a real device (the simulator may never reach that call)
if [ -f "$APP/GoogleService-Info.plist" ]; then
  if ! otool -ov "$APP/$EXE" | grep -q "GULGzip"; then
    echo "::error::$EXE is missing the NSData (GULGzip) category, so Firebase would crash at launch. Is scripts/forceLinkIosGzipCategory.rb applied?"
    exit 1
  fi
  echo "ok: NSData (GULGzip) category is linked"
fi

# An available iPhone simulator on the newest installed runtime, preferring a
# standard model ("iPhone 18 Pro"): the device list order varies between
# runners, and an unusual model (a multi-display one) booted for minutes and
# could not be screenshotted
UDID="$(xcrun simctl list -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)
runtimes = [r for r in data["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
runtimes.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
standard = re.compile(r"^iPhone \d+( Pro)?$")
for runtime in reversed(runtimes):
    phones = [
        d for d in data["devices"].get(runtime["identifier"], [])
        if d.get("isAvailable") and d["name"].startswith("iPhone")
    ]
    if phones:
        preferred = [d for d in phones if standard.match(d["name"])] or phones
        preferred.sort(key=lambda d: [int(n) for n in re.findall(r"\d+", d["name"])] or [0])
        print(preferred[-1]["udid"])
        break
')"
if [ -z "$UDID" ]; then
  echo "::error::No available iPhone simulator"
  exit 1
fi
echo "Simulator: $(xcrun simctl list devices | grep "$UDID")"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null

# Fresh install, like a reviewer's device
xcrun simctl uninstall "$UDID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install "$UDID" "$APP"

# Succeed when the app has no crash report; otherwise copy them to $OUT and fail
no_crash_reports() {
  local found=0
  for report in "$REPORTS"/"$EXE"*; do
    [ -e "$report" ] || continue
    found=1
    cp "$report" "$OUT/"
    echo "::group::Crash report $(basename "$report")"
    head -n 120 "$report"
    echo "::endgroup::"
  done
  return "$found"
}

# Fail unless the app process is still running after $2 seconds
expect_alive() {
  local stage="$1" wait="$2" pid="$3"
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot "$OUT/$stage.png" >/dev/null 2>&1 || true
  if ! kill -0 "$pid" 2>/dev/null || ! no_crash_reports; then
    echo "::error::$EXE crashed during '$stage'"
    xcrun simctl spawn "$UDID" log show --last 3m --style compact \
      --predicate "process == \"$EXE\"" >"$OUT/$stage.log" 2>&1 || true
    tail -n 80 "$OUT/$stage.log" || true
    # A process the system tears down (a launch watchdog, a scene or
    # entitlement failure) leaves no crash report; the daemons that end it
    # log why
    echo "::group::System log mentioning $EXE"
    xcrun simctl spawn "$UDID" log show --last 3m --style compact \
      --predicate "process != \"$EXE\" AND (eventMessage CONTAINS \"$EXE\" OR eventMessage CONTAINS \"$BUNDLE_ID\")" \
      2>&1 | tee "$OUT/$stage-system.log" | tail -n 60 || true
    echo "::endgroup::"
    # Crash reports can land late or under another name (a .ips named for
    # the process, or in the simulator's own log dir), so search every
    # report written since the run started for this app
    sleep 10
    echo "::group::Crash reports since start"
    find "$REPORTS" "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Logs" \
      -type f -newer "$OUT/.start" 2>/dev/null |
      while read -r report; do
        if grep -qE "$BUNDLE_ID|$EXE" "$report" 2>/dev/null; then
          cp "$report" "$OUT/" 2>/dev/null || true
          echo "--- $report"
          head -n 150 "$report"
        fi
      done
    echo "::endgroup::"
    # A Rust panic or an early exit leaves no crash report, only output
    echo "::group::App stdout/stderr"
    cat "$OUT/app-output.log" 2>/dev/null || true
    echo "::endgroup::"
    exit 1
  fi
  echo "ok: $stage (pid $pid alive after ${wait}s)"
}

# Capture the app's stdout/stderr too: a Rust panic or an early exit leaves no
# crash report, and the system log redacts most of what the app says
launch() {
  xcrun simctl launch --stdout="$OUT/app-output.log" --stderr="$OUT/app-output.log" \
    "$UDID" "$BUNDLE_ID" | awk '{print $NF}'
}

# 1. Cold launch, long enough for the web app to boot and run its startup work
PID="$(launch)"
expect_alive "cold-launch" 45 "$PID"

# 2. Background it (work keyed on the page going hidden runs here), then come
# back
xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null
sleep 10
PID="$(launch)"
expect_alive "resume" 15 "$PID"

# 3. Kill and relaunch, which loads whatever the first runs left behind
xcrun simctl terminate "$UDID" "$BUNDLE_ID"
sleep 2
PID="$(launch)"
expect_alive "relaunch" 30 "$PID"

echo "iOS launch smoke test passed"
