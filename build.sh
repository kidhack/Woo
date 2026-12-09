#!/bin/sh
# build.sh - build Woo.app from this folder.
#   sh build.sh            build ./build/Woo.app (signed ad hoc; no certificate needed)
#   sh build.sh --install  also copy it to /Applications (quitting a running Woo first) and open it
#
# release.sh sets these; you normally don't:
#   WOO_VERSION        the version, X.Y.Z (default: the latest vX.Y.Z tag, or 0.0.0)
#   WOO_SIGN_IDENTITY  a Developer ID Application identity: sign with it and the hardened runtime
#                      (default: ad hoc)
#   WOO_UPDATES=1      put Sparkle's feed in Info.plist, so the app checks for updates. Builds without it
#                      never check, so a build of your own isn't replaced by a release.
set -e
cd "$(dirname "$0")"

# Sparkle's public key for update signatures (the private key is in the maintainer's Keychain)
SPARKLE_PUBLIC_KEY="l3cQkpQWjY3cE72OmkpDSI7IfBVequijo6u519mS4ro="
FEED_URL="https://github.com/kidhack/Woo/releases/latest/download/appcast.xml"

VERSION="${WOO_VERSION:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-0.0.0}"
case "$VERSION" in
  *[!0-9.]* | .* | *. | *..*) echo "version must be X.Y.Z, not $VERSION" >&2; exit 1 ;;
esac
IFS=. read -r MAJOR MINOR PATCH EXTRA <<EOF
$VERSION
EOF
if [ -z "$PATCH" ] || [ -n "$EXTRA" ] || [ "$MINOR" -gt 99 ] || [ "$PATCH" -gt 99 ]; then
  echo "version must be X.Y.Z with Y and Z under 100, not $VERSION" >&2; exit 1
fi
# CFBundleVersion, which Sparkle compares: always increasing with the version, and no commit needed to bump it
BUILD=$((MAJOR * 10000 + MINOR * 100 + PATCH))

IDENTITY="${WOO_SIGN_IDENTITY:--}"
if [ "$WOO_UPDATES" = 1 ] && [ -z "$SPARKLE_PUBLIC_KEY" ]; then
  echo "WOO_UPDATES=1 needs SPARKLE_PUBLIC_KEY in build.sh" >&2; exit 1
fi

# SwiftPM records the deployment target (14.0) as the SDK the app was built with, and macOS draws an app
# for the SDK it was built with: as 14.0, Woo got the old controls instead of the current ones. Record
# the SDK this build really uses; Woo still runs on macOS 14 and later.
SDK_VERSION="$(xcrun --show-sdk-version)"
LINK_SDK="-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker $SDK_VERSION"
swift build -c release --product Woo $LINK_SDK
swift build -c release --product WooHook $LINK_SDK
BIN="$(swift build -c release --show-bin-path)/Woo"
APP=build/Woo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Woo"
cp "$(dirname "$BIN")/WooHook" "$APP/Contents/MacOS/woo-hook"
# the Gmail badge extension, which Settings copies out for the browser to load
cp -R Extensions/GmailBadge "$APP/Contents/Resources/Woo Gmail Badge"
# Sparkle, without its XPC services: they are only for sandboxed apps
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Woo"

# The app icon, made in Icon Composer. actool comes with Xcode (not the Command Line Tools alone), so
# without it the app just gets the generic icon. It writes Assets.car for macOS 26 and later and
# AppIcon.icns for older systems.
if xcrun --find actool >/dev/null 2>&1; then
  # absolute paths: actool runs in a helper process that resolves relative ones against its own folder
  ICON_TMP="$(mktemp -d)"
  if ! xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon AppIcon \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$ICON_TMP/icon.plist" --output-format human-readable-text >"$ICON_TMP/log"; then
    cat "$ICON_TMP/log" >&2; rm -rf "$ICON_TMP"; exit 1
  fi
  rm -rf "$ICON_TMP"
  ICON_KEYS="
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>"
else
  echo "note: Xcode's actool isn't available, so Woo.app gets the generic icon" >&2
fi

if [ "$WOO_UPDATES" = 1 ]; then
  UPDATE_KEYS="
  <key>SUFeedURL</key><string>$FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
  <key>SURequireSignedFeed</key><true/>
  <key>SUVerifyUpdateBeforeExtraction</key><true/>
  <key>SUEnableSystemProfiling</key><false/>"
fi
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
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Lights the Wooting light bar when something needs you.</string>$ICON_KEYS$UPDATE_KEYS
</dict>
</plist>
PLIST

# Sign from the inside out (never --deep), as Sparkle's documentation describes for apps built outside Xcode.
if [ "$IDENTITY" = - ]; then
  # Ad hoc, with the app's designated requirement pinned to the bundle id: the default one is the build's
  # hash, so every rebuild looked like a new app to the Keychain and asked again for the calendar feed.
  sign() { codesign --force --sign - --timestamp=none "$@"; }
  APP_REQUIREMENT='designated => identifier "com.kidhack.woo"'
else
  # Developer ID: hardened runtime and a secure timestamp, as notarization requires. The designated
  # requirement is the default one (bundle id and team), which stays the same from one release to the next.
  sign() { codesign --force --sign "$IDENTITY" --options runtime --timestamp "$@"; }
fi
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign --identifier com.kidhack.woo.hook "$APP/Contents/MacOS/woo-hook"
if [ -n "$APP_REQUIREMENT" ]; then sign -r="$APP_REQUIREMENT" "$APP"; else sign "$APP"; fi
codesign --verify --strict "$APP"
vtool -show-build "$APP/Contents/MacOS/Woo" | grep -q "sdk $SDK_VERSION" || { echo "Woo isn't marked as built with SDK $SDK_VERSION" >&2; exit 1; }
echo "built $APP $VERSION ($BUILD)$([ "$IDENTITY" = - ] && echo ', ad hoc')$([ "$WOO_UPDATES" = 1 ] && echo ', checks for updates')"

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
