# NetPulse

macOS のメニューバーに常駐して、IP アドレスとネットワークの状態を表示するアプリです。
「ネットにつながらない」ときに、**Mac・ルーター・回線・DNS のどこが原因か**を数秒で切り分けます。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/popup-dark.png">
    <img src="docs/images/popup-light.png" alt="NetPulse のポップアップ。原因の候補、段階チェックの結果、回線の安定性、Wi-Fi、接続、traceroute を表示している" width="420">
  </picture>
</p>

> スクリーンショットの IP アドレスはダミーの値です（ドキュメント用に予約されたアドレス）。

## 特長

- **メニューバーで状態がひと目でわかる**：🟢 正常 / 🟡 一部異常 / 🔴 外部につながらない
- **原因の候補を1行で表示**：例「ルーターまでは届くが外に出られない → 回線かプロバイダーの障害の可能性」
- **手前から順に確認**：Mac → ルーター → 外部への接続 → DNS → Web
- **信頼できる宛先だけに問い合わせ**：Cloudflare・Google・Apple のみ（[一覧](#通信する宛先)）
- **解析（アナリティクス）・クラッシュレポートの送信・自動アップデートなし**

## メニューバーの表示

ポップアップ右下の ⚙︎ から、4種類の表示を切り替えられます。

| 表示形式 | 見た目 |
| --- | --- |
| 2段（初期設定）：上段グローバルIP／下段ローカルIP | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-twoLines-dark.png"><img src="docs/images/menubar-twoLines-light.png" alt="2段表示" height="60"></picture> |
| グローバルIPのみ | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-globalOnly-dark.png"><img src="docs/images/menubar-globalOnly-light.png" alt="グローバルIPのみ" height="60"></picture> |
| ローカルIPのみ | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-localOnly-dark.png"><img src="docs/images/menubar-localOnly-light.png" alt="ローカルIPのみ" height="60"></picture> |
| 色のみ（画面共有などで IP を見せたくないとき） | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-colorOnly-dark.png"><img src="docs/images/menubar-colorOnly-light.png" alt="色のみ" height="60"></picture> |

## チェックする内容

### 段階チェック

| 段階 | 確認すること |
| --- | --- |
| 1. 自分のMac | ネットワークにつながっているか、IP を取得できているか（169.254.x.x なら DHCP の失敗） |
| 2. ルーター | デフォルトゲートウェイへの ping |
| 3. 外部への接続 | 8.8.8.8（Google）・1.1.1.1（Cloudflare）への ping |
| 4. DNS | ルーターが配布しているDNS・8.8.8.8・1.1.1.1 に直接問い合わせて、名前解決できるか |
| 5. Web | cloudflare.com・www.apple.com に HTTPS で接続できるか、ホテルなどのログイン画面で止まっていないか |

ping を通さないネットワーク（会社・公衆 Wi-Fi など）でも誤って 🔴 にならないよう、DNS や HTTPS の結果と合わせて判定します。

### 追加の診断

- 回線の安定性：ゲートウェイと 8.8.8.8 への20回の ping で、応答時間・ジッター・パケットロスを計測
- Wi-Fi：電波強度、ノイズ、チャンネル（帯域・幅）、リンク速度、規格、セキュリティ方式、MAC アドレスがプライベートかどうか（ネットワーク名は「Wi-Fi 設定を開く」ボタンからシステム設定で確認）
- 接続：VPN・プロキシの有無、MTU、IPv6 で外部に接続できるか
- traceroute：ボタンを押すと、8.8.8.8 までの経路のどこで止まっているかを表示

### 実行するタイミング

| タイミング | 内容 |
| --- | --- |
| 60秒ごと（バックグラウンド） | 段階チェック1〜4（メニューバーの色を更新） |
| ポップアップを開いたとき | traceroute 以外のすべて（前回から30秒以内なら前回の結果を表示） |
| ネットワークが変わったとき・スリープから復帰したとき | traceroute 以外のすべて |
| 「すべて再チェック」 | traceroute 以外のすべて |

待機中の CPU 使用率はほぼ 0% です。

## 通信する宛先

アプリが外部と通信するのは、次の宛先だけです。

| 用途 | 宛先 | 運営 |
| --- | --- | --- |
| グローバルIPの取得 | `https://1.1.1.1/cdn-cgi/trace`、`https://[2606:4700:4700::1111]/cdn-cgi/trace` | Cloudflare |
| 外部への ping | `8.8.8.8`、`1.1.1.1` | Google、Cloudflare |
| DNS の確認 | `8.8.8.8`、`1.1.1.1`（問い合わせる名前は `google.com`・`apple.com`） | Google、Cloudflare |
| Web の確認 | `https://cloudflare.com`、`https://www.apple.com` | Cloudflare、Apple |
| ログイン画面の検出 | `http://captive.apple.com/hotspot-detect.html` | Apple |
| traceroute（ボタンを押したときだけ） | `8.8.8.8` | Google |

このほか、LAN 内のルーター（ゲートウェイ・ルーターが配布しているDNS）と通信します。
アプリ独自のサーバー、解析（アナリティクス）、クラッシュレポートの送信先はありません。

## 求める許可

| 許可 | 理由 |
| --- | --- |
| ローカルネットワーク | ルーターが配布しているDNSに直接問い合わせるために使います。LAN 内の他の機器を探したり、通信したりすることはありません。許可しない場合、その項目だけ「確認できません」と表示します |

## インストール

動作環境：**macOS 27 以降**（Apple シリコン搭載の Mac）

1. [Releases](https://github.com/ynug/netpulse-menubar/releases) から `NetPulse-vX.Y.Z.dmg` をダウンロードします
2. （任意）チェックサムを確認します
   ```sh
   shasum -a 256 -c NetPulse-vX.Y.Z.dmg.sha256
   ```
3. dmg を開き、NetPulse を「アプリケーション」フォルダにドラッグします
4. 「アプリケーション」フォルダから起動します。メニューバーに表示されます（Dock には表示されません）

配布している dmg とアプリは、Developer ID で署名し、Apple の公証を受けています。
ログイン時に自動で起動したい場合は、ポップアップ右下の ⚙︎ →「ログイン時に起動」をオンにしてください。

## ソースからビルドする

Xcode 最新版が必要です。

```sh
git clone https://github.com/ynug/netpulse-menubar.git
cd netpulse-menubar

# ロジックのユニットテスト
swift test --package-path Packages/NetPulseKit

# ビルドして起動（ローカル実行用の署名）
xcodebuild build -project NetPulse.xcodeproj -scheme NetPulse -configuration Debug -derivedDataPath build/DerivedData
open build/DerivedData/Build/Products/Debug/NetPulse.app
```

自分の Apple Developer のチームで署名したい場合は、`Config/Local.xcconfig.example` を `Config/Local.xcconfig` にコピーして Team ID を書いてください（このファイルは Git の管理対象外です）。

スクリーンショットは、ダミーの値で表示するデモモードから書き出しています（`scripts/export-screenshots.sh`）。

## ライセンス

[MIT License](LICENSE)
