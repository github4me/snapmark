#!/bin/bash
# Builds build/Snapmark.pkg, signed for the Mac App Store and ready to upload with Transporter.
#
# Needs, from the Apple Developer account that will publish the app:
#   - an "Apple Distribution" certificate and a "Mac Installer Distribution" certificate
#     (the second shows as "3rd Party Mac Developer Installer"), both in the login keychain;
#   - an App ID for the bundle ID, and a Mac App Store provisioning profile for it.
#
# Usage:
#   BUNDLE_ID=com.example.snapmark TEAM_ID=ABCDE12345 PROFILE=~/Downloads/Snapmark.provisionprofile \
#     Scripts/package-appstore.sh
#
# Optional: VERSION (shown in the store, default from Info.plist) and BUILD_NUMBER (must go up
# with every upload, default from Info.plist); APP_IDENTITY and PKG_IDENTITY to name the
# certificates when the keychain holds more than one of a kind.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${BUNDLE_ID:?Set BUNDLE_ID to the bundle ID registered for the app}"
: "${TEAM_ID:?Set TEAM_ID to the 10-character Apple Developer team ID}"
: "${PROFILE:?Set PROFILE to the path of the Mac App Store provisioning profile}"
APP_IDENTITY=${APP_IDENTITY:-Apple Distribution}
PKG_IDENTITY=${PKG_IDENTITY:-3rd Party Mac Developer Installer}
[ -f "$PROFILE" ] || { echo "No provisioning profile at $PROFILE" >&2; exit 1; }

./build.sh

STAGE=build/appstore
APP=$STAGE/Snapmark.app
PKG=build/Snapmark.pkg
rm -rf "$STAGE" "$PKG"
mkdir -p "$STAGE"
cp -R build/Snapmark.app "$APP"

PLIST=$APP/Contents/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$PLIST"
[ -z "${VERSION:-}" ] || /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
[ -z "${BUILD_NUMBER:-}" ] || /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"

# The store build's entitlements are the sandbox ones plus the two that tie it to the profile.
ENTITLEMENTS=$STAGE/Snapmark.entitlements
cp Resources/Snapmark.entitlements "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM_ID.$BUNDLE_ID" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM_ID" "$ENTITLEMENTS"

# Files that came through a browser carry a quarantine mark, which the store rejects.
xattr -cr "$APP"

codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP"
productbuild --component "$APP" /Applications --sign "$PKG_IDENTITY" "$PKG"

echo "Built $PKG ($BUNDLE_ID $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST") build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"))"
echo "Upload it with the Transporter app."
