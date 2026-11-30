#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ICON_WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/driveviewer-icon.XXXXXX")"
trap 'rm -rf "$ICON_WORKDIR"' EXIT
mkdir -p "$ICON_WORKDIR/DriveViewer.iconset"
swift scripts/create-icon.swift "$ICON_WORKDIR/DriveViewer.iconset"
iconutil -c icns "$ICON_WORKDIR/DriveViewer.iconset" -o Resources/DriveViewer.icns
