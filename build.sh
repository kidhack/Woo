#!/bin/sh
# build.sh - build Woo.app from this folder.
#   sh build.sh            build ./build/Woo.app
#   sh build.sh --install  also copy it to /Applications (quitting a running Woo first) and open it
set -e
cd "$(dirname "$0")"
VERSION=1.0
swift build -c release --product Woo
swift build -c release --product WooHook
BIN="$(swift build -c release --show-bin-path)/Woo"
APP=build/Woo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Woo"
cp "$(dirname "$BIN")/WooHook" "$APP/Contents/MacOS/woo-hook"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Woo</string>
  <key>CFBundleDisplayName</key><string>Woo</string>
  <key>CFBundleIdentifier</key><string>com.kidhack.woo</string>
  <key>CFBundleExecutable</key><string>Woo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Lights the Wooting light bar when something needs you.</string>
</dict>
</plist>
PLIST
# Ad hoc signing, with the designated requirement pinned to the bundle id: the default one is the build's
# hash, so every rebuild looked like a new app to the Keychain and asked again for the calendar feed.
codesign --force --sign - --timestamp=none -r='designated => identifier "com.kidhack.woo"' "$APP"
echo "built $APP"
if [ "$1" = "--install" ]; then
  osascript -e 'with timeout of 5 seconds' -e 'tell application id "com.kidhack.woo" to quit' -e 'end timeout' >/dev/null 2>&1 || true
  sleep 1
  # a Woo stuck on a Keychain prompt can't answer the quit
  pkill -f '/Applications/Woo.app/Contents/MacOS/Woo$' 2>/dev/null && sleep 1 || true
  rm -rf /Applications/Woo.app
  cp -R "$APP" /Applications/Woo.app
  open /Applications/Woo.app
  echo "installed /Applications/Woo.app"
fi
