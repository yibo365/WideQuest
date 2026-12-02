#!/bin/zsh
# Build "WideQuest.app" into build/ (no Xcode project needed; uses Xcode's toolchain because
# the Command Line Tools lack the SwiftUI macro plugins).
#   scripts/bundle.sh            release build
#   scripts/bundle.sh --open     build and launch
set -e
cd ${0:A:h}/..
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
VERSION=$(cat VERSION)
swift build -c release
APP="build/WideQuest.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/QuestStudio "$APP/Contents/MacOS/QuestStudio"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>WideQuest</string>
  <key>CFBundleDisplayName</key><string>WideQuest</string>
  <key>CFBundleIdentifier</key><string>${QS_BUNDLE_ID:-fun.no996.queststudio}</string>
  <key>CFBundleExecutable</key><string>QuestStudio</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>The remote page lets the headset browser or a phone on your Wi-Fi start and stop recordings.</string>
</dict></plist>
PLIST
[ -f assets/AppIcon.icns ] && cp assets/AppIcon.icns "$APP/Contents/Resources/" && /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "built $APP ($VERSION)"
[ "$1" = "--open" ] && open "$APP"
true
