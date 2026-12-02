#!/bin/bash
# README 用のスクリーンショットを、デモモード（ダミーの値）で書き出して docs/images に置く
# 実際の IP アドレスや SSID は写らない。画面収録の権限も不要
# 使い方: scripts/export-screenshots.sh
set -euo pipefail

cd "$(dirname "$0")/.."

DERIVED_DATA="build/DerivedData"
APP="$DERIVED_DATA/Build/Products/Debug/NetPulse.app"
OUTPUT="$(mktemp -d)"
trap 'rm -rf "$OUTPUT"' EXIT

xcodebuild build \
    -project NetPulse.xcodeproj \
    -scheme NetPulse \
    -configuration Debug \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    -quiet

"$APP/Contents/MacOS/NetPulse" --export-screenshots "$OUTPUT"
rm -f default.profraw

mkdir -p docs/images
cp "$OUTPUT"/popup-*.png docs/images/
cp "$OUTPUT"/menubar-*.png docs/images/
echo "docs/images を更新しました"
