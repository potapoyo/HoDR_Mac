#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?Usage: package-release.sh X.Y.Z OUTPUT_DIRECTORY}"
OUTPUT_DIR="${2:?Usage: package-release.sh X.Y.Z OUTPUT_DIRECTORY}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Invalid version: %s (expected X.Y.Z)\n' "$VERSION" >&2
    exit 1
fi
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/driveviewer-release.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
APP="$WORK_DIR/DriveViewer.app"
APP_VERSION="$VERSION" ./scripts/build-app.sh "$APP"
# Ad hoc signing preserves code integrity; this is not Developer ID signing.
codesign --force --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/DriveViewer")"
if [[ "$ARCHS" != "arm64" ]]; then
    printf 'Expected arm64 build, got: %s\n' "$ARCHS" >&2
    exit 1
fi
mkdir -p "$WORK_DIR/image"
ditto "$APP" "$WORK_DIR/image/DriveViewer.app"
ln -s /Applications "$WORK_DIR/image/Applications"
cat > "$WORK_DIR/image/お読みください.txt" <<'TEXT'
Drive Viewer for Mac

DriveViewer.app を Applications フォルダへドラッグしてインストールします。
Apple Silicon 搭載 Mac と macOS 13 以降が必要です。
この版は Apple Developer ID による署名と Apple の公証を受けていません。
初回起動時に警告が出た場合は、配布元の信頼性を確認したうえで、
システム設定 → プライバシーとセキュリティ → このまま開く を選んでください。
「このまま開く」はアプリを開こうとした後、約1時間表示されます。
詳しくは配布元の Release ページをご覧ください。
TEXT
DMG="$OUTPUT_DIR/DriveViewer-$VERSION-macOS-arm64.dmg"
if [[ -e "$DMG" ]]; then printf 'File already exists: %s\n' "$DMG" >&2; exit 1; fi
hdiutil create -quiet -volname "Drive Viewer $VERSION" -srcfolder "$WORK_DIR/image" -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
(cd "$OUTPUT_DIR" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
printf '配布ファイル: %s\n' "$DMG"
