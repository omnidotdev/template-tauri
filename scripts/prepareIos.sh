#!/usr/bin/env bash
# Generate the iOS Xcode project and apply every native patch to it. Run it
# before any iOS build that ships or gets tested: the launch smoke test
# (native-smoke.yml) and any store build use it, so the smoke test always runs
# the same native project that ships. Add product patches here, not in a
# workflow, so both paths pick them up
#
# macOS only. Firebase fixes apply only when a patch has already placed a
# GoogleService-Info.plist in the app group, so apps without Firebase skip them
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

# Add product patches that write into gen/apple here (e.g. one that drops a
# GoogleService-Info.plist into the app group), before the Firebase fixes below

# The patch scripts edit the pbxproj through the xcodeproj gem
if [ -f Gemfile ]; then
  ruby_cmd=(bundle exec ruby)
else
  gem list -i xcodeproj >/dev/null || gem install --no-document xcodeproj
  ruby_cmd=(ruby)
fi
pbxproj="$(compgen -G "src-tauri/gen/apple/*.xcodeproj/project.pbxproj")"

# iPhone-only: an iPad build traps at launch on the iOS 27 SDK; see the script
"${ruby_cmd[@]}" scripts/setIosIphoneOnly.rb
if grep -qE 'TARGETED_DEVICE_FAMILY = "?1,2"?;' "$pbxproj"; then
  echo "::error::the iOS project still targets iPad after the iPhone-only step"
  exit 1
fi

if compgen -G "src-tauri/gen/apple/*_iOS/GoogleService-Info.plist" >/dev/null; then

  # A plist on disk is not bundled unless it is a target resource, and Firebase
  # crashes at launch without it. Fail here, before the costly compile
  "${ruby_cmd[@]}" scripts/addIosPlistToTarget.rb
  if ! grep -q "GoogleService-Info.plist" "$pbxproj"; then
    echo "::error::GoogleService-Info.plist is not referenced in the pbxproj after the add step"
    exit 1
  fi

  # Keep Firebase's NSData gzip category in the binary, or Firebase aborts on
  # its first request after launch; see the script
  "${ruby_cmd[@]}" scripts/forceLinkIosGzipCategory.rb
  if ! grep -q -- '_GULNSDataZlibErrorDomain' "$pbxproj"; then
    echo "::error::the GULGzip force-link flag is missing from OTHER_LDFLAGS after the add step"
    exit 1
  fi
fi
