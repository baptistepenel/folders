#!/bin/zsh
# Build Folders.app (release) next to this script. Usage: ./build-app.sh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Folders.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/release/Folders $APP/Contents/MacOS/Folders

# App icon: render 1024px PNG from the app itself, then build the .icns
TMP=$(mktemp -d)
.build/release/Folders --export-icon $TMP/icon.png
mkdir $TMP/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s $TMP/icon.png --out $TMP/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) $TMP/icon.png --out $TMP/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $TMP/AppIcon.iconset -o $APP/Contents/Resources/AppIcon.icns

# Violet accent colour, so native controls (focus rings, toggles, buttons) follow the brand
mkdir -p $TMP/Assets.xcassets/AccentColor.colorset
echo '{"info":{"version":1,"author":"xcode"}}' > $TMP/Assets.xcassets/Contents.json
cat > $TMP/Assets.xcassets/AccentColor.colorset/Contents.json <<JSON
{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"0.500","green":"0.360","blue":"0.950","alpha":"1.000"}}}],"info":{"version":1,"author":"xcode"}}
JSON
xcrun actool $TMP/Assets.xcassets --compile $APP/Contents/Resources --platform macosx \
  --minimum-deployment-target 15.0 --output-partial-info-plist $TMP/partial.plist >/dev/null
rm -rf $TMP
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Folders</string>
  <key>CFBundleIdentifier</key><string>local.folders</string>
  <key>CFBundleExecutable</key><string>Folders</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
  <key>CFBundleAllowMixedLocalizations</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSAccentColorName</key><string>AccentColor</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Folders asks Finder to empty the Trash.</string>
</dict></plist>
PLIST
# Declare French + English so system text (menus, folder names like "Téléchargements") follows the Mac's language
mkdir -p $APP/Contents/Resources/en.lproj $APP/Contents/Resources/fr.lproj
# Sign with a stable identity when one exists (e.g. the "Apple Development" cert Xcode creates).
# macOS ties permissions like Full Disk Access to the signature: an ad-hoc signature changes on every
# build, so permissions would be asked again each time. Override with SIGN_ID="..." if needed.
SIGN_ID=${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}
if [[ -n "$SIGN_ID" ]]; then
  codesign --force --deep --sign "$SIGN_ID" $APP
else
  echo "No signing identity found: ad-hoc signing (permissions will be asked again after each build)."
  codesign --force --sign - $APP
fi
echo "Built $(pwd)/$APP"
