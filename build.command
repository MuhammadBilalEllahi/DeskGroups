#!/bin/bash
# Double-click to build DeskGroups, test it, and install it in ~/Applications.
# With --share it installs nothing and makes a zip for other people instead (see share.command).
set -eu
cd "$(dirname "$0")"
fail() { echo; echo "NOT INSTALLED: $1"; exit 1; }

xcrun --find swiftc >/dev/null 2>&1 || fail "Apple's developer tools were not found. Open Xcode once, or run: xcode-select --install"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
APP="$TMP/DeskGroups.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DeskGroups</string>
<key>CFBundleIdentifier</key><string>local.deskgroups</string>
<key>CFBundleExecutable</key><string>DeskGroups</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>3.10</string>
<key>CFBundleVersion</key><string>26</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P

echo "Building..."
compile() {
  xcrun swiftc -O -swift-version 5 -target "$1-apple-macos14.0" Core.swift Window.swift Overlay.swift Welcome.swift main.swift \
    -o "$2" || fail "the build had errors. Copy the text above and send it to Claude."
}
if [ "${1:-}" = "--share" ]; then
  compile arm64 "$TMP/arm64"; compile x86_64 "$TMP/x86_64"      # Apple silicon and Intel in one app
  lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/DeskGroups"
else
  compile "$(uname -m)" "$APP/Contents/MacOS/DeskGroups"
fi
echo "Testing..."
"$APP/Contents/MacOS/DeskGroups" --selftest || fail "a self-test failed. Copy the text above and send it to Claude."
if [ "${1:-}" = "--share" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
  ZIP="$PWD/build/DeskGroups-$VERSION.zip"
  mkdir -p build; rm -f "$ZIP"
  RELEASE=$(cat .signing-release 2>/dev/null || true)      # a Developer ID Application certificate, named in this file
  if [ -n "$RELEASE" ]; then
    codesign --force --options runtime --timestamp --sign "$RELEASE" "$APP" || fail "signing failed."
    ditto -c -k --keepParent "$APP" "$ZIP"
    # Needs a login saved once with: xcrun notarytool store-credentials DeskGroups
    xcrun notarytool submit "$ZIP" --keychain-profile DeskGroups --wait | tee "$TMP/notary"
    grep -q "status: Accepted" "$TMP/notary" || { rm -f "$ZIP"; fail "Apple did not notarize the app."; }
    xcrun stapler staple "$APP" || fail "stapling failed."
    rm -f "$ZIP"
    echo "Signed with Developer ID and notarized: opens without a warning."
  else
    # No personal development certificate here: it would not remove the warning, and it carries a person's name.
    codesign --force --sign - "$APP" || fail "signing failed."
    echo "NOT notarized: no Developer ID certificate is named in .signing-release. People must allow it once in Privacy & Security."
  fi
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Ready to share: $ZIP"
  exit 0
fi

# A stable signature lets macOS keep the permission after each build. The file .signing (not in Git) names the
# certificate to use. Never pick one by itself: a Mac can hold certificates that belong to someone else.
IDENTITY=$(cat .signing 2>/dev/null || true)
codesign --force --sign "${IDENTITY:--}" "$APP" || fail "signing failed."

pkill -x DeskGroups 2>/dev/null && sleep 1 || true
# A copy started from Xcode is held by its debugger and ignores a normal quit.
pkill -9 -x DeskGroups 2>/dev/null && sleep 1 || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/DeskGroups.app"
cp -R "$APP" "$HOME/Applications/DeskGroups.app"
open "$HOME/Applications/DeskGroups.app"
echo
echo "Installed. To show groups in Mission Control, turn on DeskGroups in Privacy & Security > Accessibility."
