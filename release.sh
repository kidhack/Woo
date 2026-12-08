#!/bin/sh
# release.sh - publish a signed, notarized Woo release on GitHub. Maintainer only: it needs the maintainer's
# Developer ID certificate, notarization credentials and Sparkle signing key (see CONTRIBUTING.md).
#
#   sh release.sh X.Y.Z notes.md
#
# notes.md is Markdown: it becomes the GitHub release notes and the text Sparkle shows in the update window.
# Run it from main, in sync with origin, with no local changes. It builds with build.sh, signs with your
# Developer ID Application identity (the only one in your Keychain, or WOO_SIGN_IDENTITY), notarizes with the
# notarytool profile "woo", staples, zips, signs the zip and appcast.xml with Sparkle's key from your
# Keychain, and creates the release vX.Y.Z with both attached. Nothing is committed: the app reads
# appcast.xml from the latest release.
set -e
cd "$(dirname "$0")"
die() { echo "release.sh: $*" >&2; exit 1; }

VERSION="$1"; NOTES="$2"
[ -n "$VERSION" ] && [ -f "$NOTES" ] || die "usage: sh release.sh X.Y.Z notes.md"
case "$VERSION" in v*) die "give the version without the v: ${VERSION#v}" ;; esac
TAG="v$VERSION"
REPO=kidhack/Woo
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin
OUT=build/release

# ---------- checks, before anything slow ----------
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "switch to main first"
[ -z "$(git status --porcelain)" ] || die "commit or stash your changes first"
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main isn't in sync with origin/main"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 && die "release $TAG already exists"
case "$(cat "$NOTES")" in *']]>'*) die "the notes can't contain ]]>" ;; esac

# Sparkle installs only a higher CFBundleVersion, so the version must be above the latest release's
build_number() { echo "$1" | awk -F. '{ print $1 * 10000 + $2 * 100 + $3 }'; }
LATEST=$(gh release view --repo "$REPO" --json tagName --jq .tagName 2>/dev/null | sed 's/^v//')
if [ -n "$LATEST" ] && [ "$(build_number "$VERSION")" -le "$(build_number "$LATEST")" ]; then
  die "$VERSION isn't above the latest release, $LATEST"
fi

if [ -z "$WOO_SIGN_IDENTITY" ]; then
  # by its SHA-1, so the certificate's name (for an individual account, a legal name) isn't printed
  IDS=$(security find-identity -v -p codesigning | grep '"Developer ID Application' | awk '{ print $2 }')
  [ -n "$IDS" ] || die "no Developer ID Application identity in your Keychain (or set WOO_SIGN_IDENTITY)"
  [ "$(echo "$IDS" | wc -l)" -eq 1 ] || die "more than one Developer ID Application identity; set WOO_SIGN_IDENTITY to one"
  WOO_SIGN_IDENTITY="$IDS"
fi

[ -x "$SPARKLE_BIN/sign_update" ] || swift package resolve
KEY=$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null) || die "no Sparkle signing key in your Keychain (see CONTRIBUTING.md)"
grep -q "^SPARKLE_PUBLIC_KEY=\"$KEY\"\$" build.sh || die "the Sparkle key in your Keychain doesn't match SPARKLE_PUBLIC_KEY in build.sh"
xcrun notarytool history --keychain-profile woo >/dev/null 2>&1 || die "no notarytool profile \"woo\" (see CONTRIBUTING.md)"
xcrun --find actool >/dev/null 2>&1 || die "no actool, so the release would have the generic icon: install Xcode"

# ---------- build, notarize, staple ----------
WOO_VERSION="$VERSION" WOO_SIGN_IDENTITY="$WOO_SIGN_IDENTITY" WOO_UPDATES=1 sh build.sh
APP=build/Woo.app
codesign --verify --strict --deep "$APP"   # verifying with --deep is fine; signing with it isn't
rm -rf "$OUT" && mkdir -p "$OUT"
ditto -c -k --keepParent "$APP" "$OUT/Woo-notarize.zip"
echo "notarizing (this usually takes a few minutes)…"
RESULT=$(xcrun notarytool submit "$OUT/Woo-notarize.zip" --keychain-profile woo --wait --output-format json || true)
STATUS=$(echo "$RESULT" | plutil -extract status raw -o - - 2>/dev/null || true)
if [ "$STATUS" != Accepted ]; then
  ID=$(echo "$RESULT" | plutil -extract id raw -o - - 2>/dev/null || true)
  die "notarization: ${STATUS:-failed}. Details: xcrun notarytool log $ID --keychain-profile woo"
fi
rm "$OUT/Woo-notarize.zip"
xcrun stapler staple "$APP"
spctl --assess --type execute "$APP" || die "Gatekeeper doesn't accept the stapled app"
ditto -c -k --keepParent "$APP" "$OUT/Woo.zip"

# ---------- appcast ----------
ENCLOSURE=$("$SPARKLE_BIN/sign_update" "$OUT/Woo.zip")   # sparkle:edSignature="…" length="…"
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Woo</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Woo $VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$(build_number "$VERSION")</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[$(cat "$NOTES")]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/Woo.zip" type="application/octet-stream" $ENCLOSURE/>
    </item>
  </channel>
</rss>
XML
"$SPARKLE_BIN/sign_update" "$OUT/appcast.xml"   # embeds the feed's signature (the app requires a signed feed)

# ---------- publish ----------
gh release create "$TAG" "$OUT/Woo.zip" "$OUT/appcast.xml" --repo "$REPO" --target "$(git rev-parse HEAD)" \
  --title "Woo $VERSION" --notes-file "$NOTES"
echo "released $TAG: https://github.com/$REPO/releases/tag/$TAG"
