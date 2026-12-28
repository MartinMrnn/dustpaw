#!/bin/bash
# Builds Dustpaw.app next to this script. Works with the Command Line Tools alone.
set -euo pipefail
cd "$(dirname "$0")"

# The macOS 27 SDK needs Xcode's SwiftUI macro plugin; the 26 SDK does not.
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
if ! xcodebuild -version >/dev/null 2>&1 && [ -d "$sdk" ]; then export SDKROOT="$sdk"; fi

swift build -c release
bin=$(swift build -c release --show-bin-path)
app=Dustpaw.app/Contents
rm -rf Dustpaw.app
mkdir -p "$app/MacOS" "$app/Resources" .build/Dustpaw.iconset
cp "$bin/Dustpaw" "$app/MacOS/Dustpaw"
for s in 16 32 128 256 512; do
  sips -z $s $s icon.png --out ".build/Dustpaw.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) icon.png --out ".build/Dustpaw.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns .build/Dustpaw.iconset -o "$app/Resources/Dustpaw.icns"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Dustpaw</string>
  <key>CFBundleIdentifier</key><string>local.dustpaw</string>
  <key>CFBundleExecutable</key><string>Dustpaw</string>
  <key>CFBundleIconFile</key><string>Dustpaw</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.15.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Dustpaw lists your files and projects, and moves the ones you choose to the Trash.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Dustpaw lists your files and projects, and moves the ones you choose to the Trash.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Dustpaw lists your files and projects, and moves the ones you choose to the Trash.</string>
  <key>NSPhotoLibraryUsageDescription</key><string>Dustpaw weighs your photo library, to show what fills your Mac. It opens none of your pictures.</string>
  <key>NSAppleMusicUsageDescription</key><string>Dustpaw weighs your songs and films, to show what fills your Mac.</string>
</dict></plist>
PLIST
# Dustpaw in the menu bar: the same program under another name, or macOS would take one for the other.
menu="$app/Helpers/DustpawMenu.app/Contents"
mkdir -p "$menu/MacOS" "$menu/Resources"
cp "$bin/Dustpaw" "$menu/MacOS/DustpawMenu"
cp "$app/Resources/Dustpaw.icns" "$menu/Resources/"
cp "$app/Info.plist" "$menu/Info.plist"
plutil -replace CFBundleName -string "Dustpaw menu bar" "$menu/Info.plist"
plutil -replace CFBundleIdentifier -string local.dustpaw.menu "$menu/Info.plist"
plutil -replace CFBundleExecutable -string DustpawMenu "$menu/Info.plist"
plutil -insert LSUIElement -bool true "$menu/Info.plist"
for key in Desktop Documents Downloads; do plutil -remove "NS${key}FolderUsageDescription" "$menu/Info.plist"; done
plutil -remove NSPhotoLibraryUsageDescription "$menu/Info.plist"
plutil -remove NSAppleMusicUsageDescription "$menu/Info.plist"
codesign --force --sign - "$app/Helpers/DustpawMenu.app"
codesign --force --sign - Dustpaw.app
echo "Ready: $PWD/Dustpaw.app"
