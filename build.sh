#!/bin/bash
# Builds Snapmark.app into ./build and signs it ad hoc.
set -euo pipefail
cd "$(dirname "$0")"

# One universal binary: Apple silicon (arm64) and Intel (x86_64).
for ARCH in arm64 x86_64; do
	swift build -c release --triple "$ARCH-apple-macosx14.0"
done

APP=build/Snapmark.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create -output "$APP/Contents/MacOS/Snapmark" \
	.build/arm64-apple-macosx/release/Snapmark \
	.build/x86_64-apple-macosx/release/Snapmark
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Sandboxed like the App Store build, so both behave the same.
codesign --force --sign - --entitlements Resources/Snapmark.entitlements "$APP"

echo "Built $APP"
