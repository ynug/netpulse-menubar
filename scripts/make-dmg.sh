#!/bin/bash
# アプリから配布用の .dmg を作る（「Applications にドラッグ」の案内付き）
# 使い方: scripts/make-dmg.sh <NetPulse.app のパス> <出力する .dmg のパス>
# macOS 標準の hdiutil だけを使う。署名・公証はこのスクリプトでは行わない
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "使い方: $0 <NetPulse.app> <出力.dmg>" >&2
    exit 1
fi

APP_PATH="$1"
DMG_PATH="$2"
VOLUME_NAME="NetPulse"

if [ ! -d "$APP_PATH" ]; then
    echo "アプリが見つかりません: $APP_PATH" >&2
    exit 1
fi

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

# dmg の中身：アプリと、アプリケーションフォルダへのショートカット
ditto "$APP_PATH" "$STAGING/$(basename "$APP_PATH")"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG_PATH"
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -quiet \
    "$DMG_PATH"

echo "作成しました: $DMG_PATH"
