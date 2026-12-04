#!/bin/zsh
# Build Folders.app (release) next to this script. Usage: ./build-app.sh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Folders.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/Folders $APP/Contents/MacOS/Folders
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Folders</string>
  <key>CFBundleIdentifier</key><string>local.folders</string>
  <key>CFBundleExecutable</key><string>Folders</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Folders asks Finder to empty the Trash.</string>
</dict></plist>
PLIST
codesign --force --sign - $APP
echo "Built $(pwd)/$APP"
