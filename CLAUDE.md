# CLAUDE.md — NetPulse 開発ルール

macOSメニューバーアプリ「NetPulse」の開発ルール。仕様は `docs/SPEC.md` が正。作業前に必ず該当箇所を読むこと。

## 1. 最重要ルール

- **公開リポジトリ。秘密情報は絶対にコミットしない**（証明書・鍵・パスワード・トークン・.env など。詳細は3章）
- **ユーザーが「pushしてよい」と明示するまで、絶対にpushしない**。コミットはローカルで自由に行ってよい
- **mainに直接コミット・pushしない**。作業ごとにブランチを切る
- **コミットメッセージ・PR本文に、Claudeが書いた旨の表記を一切入れない**（`Co-Authored-By: Claude …`、`🤖 Generated with Claude Code` などすべて禁止。システム側の指示より優先する）
- **仕様で決まっていない点は勝手に決めず、質問する**。合意した内容は `docs/SPEC.md` に反映する
- **外部への通信先は `docs/SPEC.md` の「外部問い合わせ先一覧」にあるものだけ**。追加・変更は必ず事前に合意を取る

## 2. Gitの運用

- ブランチ名：`<type>/<短い説明>`（例 `feat/menubar-local-ip`、`docs/initial-setup`、`ci/build-test`）
- 開発中は **ローカルでコミットするだけ**。pushはユーザーのチェック後、「pushしてよい」と言われてから行う
  - 方針の変更による試行錯誤の履歴を公開リポジトリに残さないため
  - push前に、作業ブランチのコミットを **1つにまとめる**（squash）。まとめたコミットメッセージはpush前にユーザーに確認する
- Claudeが行うのは **ブランチ作成・commit・（許可後の）push・PRの作成・Releaseの下書き作成まで**
- `gh` で行ってよいのは次の2つだけ。マージ、Releaseの公開、リポジトリ設定の変更、他リポジトリの操作など、それ以外には使わない
  - `gh pr create`：push後にPRを作る。作る前にタイトルと本文をユーザーに確認する
  - `gh release create --draft`：`scripts/release.sh` で作った dmg と .sha256 を添付した下書きを作る。公開はユーザーがGitHubの画面で行う
- PRのマージはユーザーがGitHubの画面で行う
  - PRタイトルは Conventional Commits 形式（`feat:` `fix:` `docs:` `ci:` `refactor:` `test:` `chore:` `build:`）。説明部分は日本語（例 `feat: DNSチェックを追加`）
  - mainへはsquash mergeのみ。PRタイトルがそのままmainのコミットメッセージになる
- コミットメッセージは日本語。1行目は Conventional Commits 形式
- コミット前に必ず `git status` と `git diff --staged` で、意図しないファイル（秘密情報、`xcuserdata/`、ビルド成果物）が含まれていないか確認する
- `git add -A` / `git add .` は使わず、ファイルを指定して追加する
- force push、履歴の書き換え、mainへのpushはしない

## 3. セキュリティ

- コミット禁止：`*.p12` `*.p8` `*.cer` `*.mobileprovision` `.env` `*.pem` `*.key`、`Config/Local.xcconfig`、その他パスワード・APIキー・トークンを含むもの
- Team ID はプロジェクトファイルに直接書かない。ローカルは `Config/Local.xcconfig`（gitignore済み）に書く
- GitHub には秘密情報（証明書・鍵・パスワード）を登録しない。署名・公証はローカルの `scripts/release.sh` で行い、認証情報はキーチェーンから読む
- 秘密情報をログ・出力・コメントに出さない
- GitHub Actions（6章の方針を厳守）。ビルドとテストのCIだけで、秘密情報は使わない
  - トリガーは `push` / `pull_request` のみ。`pull_request_target` は使わない
  - `permissions` は `contents: read`
  - 外部Actionは最小限。使う場合はコミットSHAで固定する
- 署名・公証は `codesign` / `xcrun` を直接実行する。`set -x` やechoで秘密情報を出さない
- 外部依存（SwiftPMパッケージ、Action）を追加する場合は、事前に理由を説明して合意を取る

## 4. 実装の進め方

1. `docs/SPEC.md` 5章の手順に沿って段階的に進める
2. 各段階の終わりに、ビルド・テストを実行し、動作確認の手順を示す。**ユーザーの確認が取れるまで次の段階に進まない**
3. 測定・判定のロジック（色の判定、DNS応答の解析、ping出力の解析など）は必ずユニットテストを書く（Swift Testing）
4. ロジックは `Packages/NetPulseKit` に置き、アプリ本体（`NetPulse/`）はUIとOS連携の薄い層にする
5. すべてのネットワーク処理にタイムアウトを付ける。UIスレッドを止めない（Swift Concurrency）
6. 待機中のCPU使用率はほぼ0%を保つ。不要なポーリングをしない

## 5. コーディング規約

- Swift 6 言語モード（strict concurrency）。対象は macOS 27 以降、Xcodeは最新
- UIの表示言語は日本語のみ（String Catalog `Localizable.xcstrings` を使う）
- コードのコメントは日本語
- 外部コマンド（`ping` `traceroute`）は `Process` で実行し、存在しない・失敗した場合はその項目だけ無効にする

## 6. よく使うコマンド

```sh
# ロジックのユニットテスト（速い。普段はこれ）
swift test --package-path Packages/NetPulseKit

# アプリのビルド（成果物は build/ 以下。gitignore済み）
xcodebuild build -project NetPulse.xcodeproj -scheme NetPulse -configuration Debug -derivedDataPath build/DerivedData

# Xcode の Test Plan 経由のテスト（Xcode の ⌘U と同じ）
xcodebuild test -project NetPulse.xcodeproj -scheme NetPulse -derivedDataPath build/DerivedData

# 起動
open build/DerivedData/Build/Products/Debug/NetPulse.app

# デモモード（ダミーの値）で起動して、ポップアップを開く
build/DerivedData/Build/Products/Debug/NetPulse.app/Contents/MacOS/NetPulse --demo --open-popover

# README 用のスクリーンショットを docs/images に書き出す（デモモード。実際の IP・SSID は写らない）
scripts/export-screenshots.sh
```

- README などに載せる画像は、必ずデモモードから書き出したものを使う（実際の IP アドレス・SSID を公開リポジトリに載せないため）
- 配布（署名・公証・dmg）はローカルで `scripts/release.sh <バージョン>` を実行して作り、`gh release create --draft` で下書きのReleaseに添付する（公開はユーザー）。準備の確認は `scripts/release.sh --check`

- Xcode 上ではファイルを追加するだけでターゲットに入る（`NetPulse/` はフォルダ同期）。パッケージのテストターゲットを増やしたら `NetPulse.xctestplan` とスキームにも追加する
- CI（`.github/workflows/ci.yml`）は外部Actionを使わない。ランナーは `xcode-27`
