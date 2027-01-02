#!/usr/bin/env bash
# Builds build/release/Mangle.dmg, the direct download: archives the Mangle Direct target (the app
# with Sparkle), signs it with the Developer ID certificate, then notarizes and staples the app and
# the dmg. Then it writes build/release/appcast.xml, the Sparkle feed that offers the dmg as an
# update. The Release workflow (.github/workflows/release.yml) runs it on a tag;
# docs/RELEASING.md has the steps.
#
# Notarizing signs in with an App Store Connect API key: APPLE_API_KEY (the .p8's path),
# APPLE_API_KEY_ID and APPLE_API_ISSUER. NOTARIZE=0 skips it, to try the build on your Mac.
#
# Sparkle checks updates against an EdDSA key. The script reads the private key from
# SPARKLE_ED_PRIVATE_KEY (its text, as `generate_keys -x` exports it), else from your Keychain,
# where `generate_keys --account mangle` keeps it.
set -euo pipefail

cd "$(dirname "$0")/.."

TEAM_ID=M2Q9XTMK9B
IDENTITY="Developer ID Application"
OUT=build/release
ARCHIVE="$OUT/Mangle.xcarchive"
APP="$OUT/export/Mangle.app"
DMG="$OUT/Mangle.dmg"
APPCAST="$OUT/appcast.xml"
# Outside $OUT so it survives a rebuild. Sparkle's package brings its signing tool.
PACKAGES=build/packages
SIGN_UPDATE="$PACKAGES/artifacts/sparkle/Sparkle/bin/sign_update"
REPO=https://github.com/liamo94/mangle

# Signs a file with the Sparkle key: prints an enclosure's attributes for an archive, or writes
# the signature into an appcast.
sparkle_sign() {
  if [ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then
    printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$@"
  else
    "$SIGN_UPDATE" --account mangle "$@"
  fi
}

notarize() {
  if [ "${NOTARIZE:-1}" = 0 ]; then
    echo "NOTARIZE=0, so $1 isn't notarized"
    return
  fi
  xcrun notarytool submit "$1" --wait \
    --key "$APPLE_API_KEY" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER"
}

rm -rf "$OUT"
mkdir -p "$OUT"

# The project signs automatically with Apple Development for day-to-day builds. A CI runner has
# only the Developer ID certificate, so the archive signs with that instead.
xcodebuild archive \
  -project Mangle.xcodeproj \
  -scheme "Mangle Direct" \
  -configuration Release \
  -clonedSourcePackagesDirPath "$PACKAGES" \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$IDENTITY" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  PROVISIONING_PROFILE_SPECIFIER=

cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>$IDENTITY</string>
</dict>
</plist>
EOF

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export"

ditto -c -k --keepParent "$APP" "$OUT/Mangle.zip"
notarize "$OUT/Mangle.zip"
[ "${NOTARIZE:-1}" = 0 ] || xcrun stapler staple "$APP"

# The app beside a link to /Applications, to drag it onto.
mkdir "$OUT/dmg"
ditto "$APP" "$OUT/dmg/Mangle.app"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -volname Mangle -srcfolder "$OUT/dmg" -fs HFS+ -format UDZO -ov "$DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"
notarize "$DMG"
[ "${NOTARIZE:-1}" = 0 ] || xcrun stapler staple "$DMG"

# Sparkle's appcast. It offers one version, this one. The dmg's address names the tag, not
# releases/latest, so an update that's under way isn't switched to a newer file halfway through.
# The feed itself is releases/latest/download/appcast.xml (SUFeedURL), so it goes live when the
# draft release is published. It's signed too (SURequireSignedFeed in Direct/Info.plist).
plist="$APP/Contents/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$plist")"
# After stapling: stapling changes the dmg, which would break an earlier signature.
enclosure="$(sparkle_sign "$DMG")"
cat > "$APPCAST" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Mangle</title>
    <item>
      <title>Mangle $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$REPO/releases/tag/v$version</sparkle:fullReleaseNotesLink>
      <enclosure url="$REPO/releases/download/v$version/Mangle.dmg" type="application/octet-stream" $enclosure />
    </item>
  </channel>
</rss>
EOF
sparkle_sign "$APPCAST"

codesign --verify --deep --strict "$APP"
codesign --verify "$DMG"
sparkle_sign --verify "$APPCAST"
# Without these, Sparkle can't reach its installer from inside the sandbox.
codesign -d --entitlements - --xml "$APP" 2> /dev/null | grep -q -- '-spki' \
  || { echo "The app's entitlements are missing Sparkle's mach-lookup exceptions." >&2; exit 1; }
if [ "${NOTARIZE:-1}" != 0 ]; then
  spctl --assess --type execute "$APP"
  spctl --assess --type open --context context:primary-signature "$DMG"
fi

echo "Built $DMG and $APPCAST"
