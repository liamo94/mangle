#!/usr/bin/env bash
# Builds build/release/Mangle.dmg, the direct download: archives the app, signs it with the
# Developer ID certificate, then notarizes and staples the app and the dmg. The Release workflow
# (.github/workflows/release.yml) runs it on a tag; docs/RELEASING.md has the steps.
#
# Notarizing signs in with an App Store Connect API key: APPLE_API_KEY (the .p8's path),
# APPLE_API_KEY_ID and APPLE_API_ISSUER. NOTARIZE=0 skips it, to try the build on your Mac.
set -euo pipefail

cd "$(dirname "$0")/.."

TEAM_ID=M2Q9XTMK9B
IDENTITY="Developer ID Application"
OUT=build/release
ARCHIVE="$OUT/Mangle.xcarchive"
APP="$OUT/export/Mangle.app"
DMG="$OUT/Mangle.dmg"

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
  -scheme Mangle \
  -configuration Release \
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

codesign --verify --deep --strict "$APP"
codesign --verify "$DMG"
if [ "${NOTARIZE:-1}" != 0 ]; then
  spctl --assess --type execute "$APP"
  spctl --assess --type open --context context:primary-signature "$DMG"
fi

echo "Built $DMG"
