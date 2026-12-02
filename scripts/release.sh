#!/bin/bash
# 配布用の dmg をローカルで作る：Release ビルド → Developer ID 署名 → 公証 → dmg の署名・公証 → 検証（docs/SPEC.md 6章）
#
# 使い方:
#   scripts/release.sh --check     準備ができているかを確認するだけ（ビルドしない）
#   scripts/release.sh 1.2.3       バージョン 1.2.3 の dmg を dist/ に作る
#
# 最初に1回だけ必要な準備:
#   1. キーチェーンに「Developer ID Application」の証明書がある
#      （Team ID は Config/Local.xcconfig の DEVELOPMENT_TEAM から読む。無ければ、この証明書が1つだけのときにそこから読む）
#   2. 公証用の認証情報をキーチェーンに保存する（パスワードは App 用パスワード）
#        xcrun notarytool store-credentials notary-profile --apple-id <Apple ID> --team-id <Team ID>
#
# 秘密情報はキーチェーンから読むだけで、ファイルにも画面にも出さない（set -x は使わない）
set -euo pipefail

cd "$(dirname "$0")/.."

NOTARY_PROFILE="${NOTARY_PROFILE:-notary-profile}"
LOCAL_XCCONFIG="Config/Local.xcconfig"
DIST_DIR="dist"
BUILD_DIR="build/release"

fail() {
    echo "エラー: $*" >&2
    exit 1
}

usage() {
    echo "使い方: $0 --check | <バージョン（例 1.2.3）>" >&2
    exit 1
}

# Team ID：Config/Local.xcconfig の DEVELOPMENT_TEAM。無ければ、Developer ID Application の証明書が1つだけのときにその Team ID
read_team_id() {
    local team=""
    if [ -f "$LOCAL_XCCONFIG" ]; then
        team="$(sed -n -E 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*([A-Z0-9]{10})[[:space:]]*$/\1/p' "$LOCAL_XCCONFIG" | head -n 1)"
    fi
    if [ -z "$team" ]; then
        local teams
        teams="$(security find-identity -v -p codesigning | grep "Developer ID Application" \
            | sed -n -E 's/.*\(([A-Z0-9]{10})\)".*/\1/p' | sort -u)"
        [ -n "$teams" ] || fail "キーチェーンに「Developer ID Application」の証明書がありません"
        [ "$(printf '%s\n' "$teams" | wc -l | tr -d ' ')" -eq 1 ] \
            || fail "Developer ID Application の証明書が複数のチームにあります。$LOCAL_XCCONFIG の DEVELOPMENT_TEAM で選んでください"
        team="$teams"
    fi
    printf '%s' "$team"
}

# Team ID に合う Developer ID Application の証明書（SHA-1）
find_identity() {
    local team="$1" identity
    identity="$(security find-identity -v -p codesigning \
        | grep "Developer ID Application" | grep "(${team})" | head -n 1 | awk '{print $2}')"
    [ -n "$identity" ] || fail "Team ID ${team} の「Developer ID Application」証明書がキーチェーンにありません"
    printf '%s' "$identity"
}

# 公証用の認証情報がキーチェーンにあり、使えるか（Apple の公証サービスに問い合わせる）
check_notary_profile() {
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" > /dev/null 2>&1 \
        || fail "公証用の認証情報「${NOTARY_PROFILE}」が使えません。xcrun notarytool store-credentials ${NOTARY_PROFILE} --apple-id <Apple ID> --team-id <Team ID> で保存してください"
}

check_all() {
    local team
    team="$(read_team_id)"
    echo "✓ Team ID: ${team}"
    find_identity "$team" > /dev/null
    echo "✓ Developer ID Application の証明書"
    check_notary_profile
    echo "✓ 公証用の認証情報（${NOTARY_PROFILE}）"
}

notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --timeout 30m
}

[ "$#" -eq 1 ] || usage

if [ "$1" = "--check" ]; then
    check_all
    echo "準備はできています"
    exit 0
fi

VERSION="$1"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
TAG="v${VERSION}"

# コミットしていない変更があると、配布物とソースが一致しなくなるため止める
[ -z "$(git status --porcelain)" ] || fail "コミットしていない変更があります。コミットしてから実行してください"

check_all
TEAM_ID="$(read_team_id)"
IDENTITY="$(find_identity "$TEAM_ID")"
BUILD_NUMBER="$(git rev-list --count HEAD)"
APP="${DIST_DIR}/NetPulse.app"
DMG="${DIST_DIR}/NetPulse-${TAG}.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> ロジックのユニットテスト"
swift test --package-path Packages/NetPulseKit

echo "==> Release ビルド（${VERSION}、ビルド番号 ${BUILD_NUMBER}。署名はあとで行う）"
rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$DIST_DIR"
xcodebuild build \
    -project NetPulse.xcodeproj \
    -scheme NetPulse \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$BUILD_DIR" \
    -quiet \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGNING_ALLOWED=NO
ditto "${BUILD_DIR}/Build/Products/Release/NetPulse.app" "$APP"

echo "==> Developer ID で署名"
codesign --force --timestamp --options runtime \
    --entitlements NetPulse/NetPulse.entitlements \
    --sign "$IDENTITY" \
    "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> アプリを公証（数分かかります）"
ditto -c -k --keepParent "$APP" "${WORK}/NetPulse-notarize.zip"
notarize "${WORK}/NetPulse-notarize.zip"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "==> dmg を作って署名・公証"
scripts/make-dmg.sh "$APP" "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

echo "==> Gatekeeper の検証"
spctl --assess --type execute --verbose=2 "$APP"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

(cd "$DIST_DIR" && shasum -a 256 "NetPulse-${TAG}.dmg" > "NetPulse-${TAG}.dmg.sha256")

echo
echo "できました:"
echo "  ${DMG}"
echo "  ${DMG}.sha256"
echo "gh release create ${TAG} --draft で下書きの Release を作り、この2つを添付してください"
