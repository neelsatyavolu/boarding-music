#!/bin/bash
# Builds "dist/Boarding Music.app" for Apple silicon and Intel. Signs with $APPLE_SIGNING_IDENTITY if set, otherwise ad hoc.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${BOARDING_VERSION:-$(tr -d '[:space:]' < VERSION)}"
FEED="${BOARDING_FEED:-https://raw.githubusercontent.com/neelsatyavolu/boarding-music/main/mac/appcast.xml}"
APP="dist/Boarding Music.app"; ARCHS=(--arch arm64 --arch x86_64)

swift build -c release --product BoardingMusic "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/BoardingMusic" "$APP/Contents/MacOS/Boarding Music"
cp -RX ../airlines.json ../packs.json ../logos AppIcon.icns "$APP/Contents/Resources/"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Boarding Music</string>
  <key>CFBundleDisplayName</key><string>Boarding Music</string>
  <key>CFBundleIdentifier</key><string>co.xanom.boardingmusic</string>
  <key>CFBundleExecutable</key><string>Boarding Music</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Neel Satyavolu. MIT License.</string>
  <key>SUFeedURL</key><string>${FEED}</string>
  <key>SUPublicEDKey</key><string>trP5Sr8TkVK8f9roR54y9wxFp6cYk0Urz31vu2Dp6Ng=</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUAutomaticallyUpdate</key><true/>
</dict></plist>
PLIST

# Inside out: Sparkle's helpers, the framework, then the app.
sign() {
  if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then codesign --force --timestamp --options runtime --sign "$APPLE_SIGNING_IDENTITY" "$@"
  else codesign --force --sign - "$@"; fi
}
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP $VERSION"
