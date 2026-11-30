#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="${1:-$PWD/DriveViewer.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/DriveViewer.icns "$APP/Contents/Resources/DriveViewer.icns"
cp "$BIN_DIR/DriveViewer" "$APP/Contents/MacOS/DriveViewer.new"
mv -f "$APP/Contents/MacOS/DriveViewer.new" "$APP/Contents/MacOS/DriveViewer"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Drive Viewer</string>
<key>CFBundleDisplayName</key><string>Drive Viewer</string>
<key>CFBundleIdentifier</key><string>local.driveviewer.mac</string>
<key>CFBundleExecutable</key><string>DriveViewer</string>
<key>CFBundleIconFile</key><string>DriveViewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
printf '作成しました: %s\n' "$APP"
