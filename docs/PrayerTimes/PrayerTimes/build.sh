#!/bin/bash
# Builds PrayerTimes.app — needs Xcode or the Command Line Tools (xcode-select --install)
set -euo pipefail
cd "$(dirname "$0")"

APP="PrayerTimes.app"
ARCH="$(uname -m)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
SWIFTC="$(xcrun -f swiftc)"
TOOLBIN="$(dirname "$SWIFTC")"
DEVDIR="$(xcode-select -p)"

# Let swiftc find Apple's macro plugins (SwiftUI, Observation…) like Xcode does
PLUGIN_FLAGS=()
SERVER="$TOOLBIN/swift-plugin-server"
for dir in \
  "$TOOLBIN/../lib/swift/host/plugins" \
  "$SDK/usr/lib/swift/host/plugins" \
  "$DEVDIR/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"; do
  if [ -d "$dir" ]; then
    if [ -x "$SERVER" ]; then
      PLUGIN_FLAGS+=(-external-plugin-path "$dir#$SERVER")
    else
      PLUGIN_FLAGS+=(-plugin-path "$dir")
    fi
  fi
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "🔨 Compiling ($ARCH, SDK: $(basename "$SDK"))…"
"$SWIFTC" -parse-as-library -O \
  -sdk "$SDK" -target "${ARCH}-apple-macos13.0" \
  "${PLUGIN_FLAGS[@]+"${PLUGIN_FLAGS[@]}"}" \
  Sources/*.swift -o "$APP/Contents/MacOS/PrayerTimes"

cp Info.plist "$APP/Contents/Info.plist"
# Optional custom notification sound: Sounds/adhan.caf (or .aiff / .wav), 30 s max
if [ -d Sounds ]; then cp Sounds/* "$APP/Contents/Resources/" 2>/dev/null || true; fi
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "✅ Built $APP"
echo "   Run it:      open $APP"
echo "   Install it:  mv $APP /Applications/"
