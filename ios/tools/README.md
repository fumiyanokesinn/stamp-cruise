# ios/tools — 実機への配布

無料の Apple ID（Personal Team）で署名した Release ビルドを、ケーブルか同じ Wi-Fi の iPhone に入れる。

## 初回

1. Xcode を開き、Settings… の Apple Accounts で Apple ID にログインする
2. Team ID を置く。環境変数 `STAMPCRUISE_TEAM_ID`、または `ios/signing.local`（git 管理外）に次の 1 行
   `STAMPCRUISE_TEAM_ID=<Team ID>`
   Team ID の作り方と確かめ方は、Team ID が無い状態で実行すると表示される
3. iPhone をケーブルで Mac につなぎ、「このコンピュータを信頼」を選ぶ
4. iPhone の 設定 → プライバシーとセキュリティ → デベロッパモード を ON にする
5. `make install-devices`（H-018 が入るまでは `ios/tools/install-devices`）
6. iPhone の 設定 → 一般 → VPN とデバイス管理 で開発元を信頼してから起動する

Team ID・UDID・端末名・Apple ID は、リポジトリ・チャット・コミットに貼らない（public リポジトリ）。

## 2 アカウントのファイル

- 場所は `ios/accounts.local.json`（git 管理外）
- 無いと `install-devices` はビルドの前に終了コード 2 で止まる（xcodegen・xcodebuild は呼ばない）。有無だけを見て、中身は読まない
- ios/tools は Keychain の値を読まない

## 2 回目以降

- 同じ Wi-Fi なら無線のままでよい。iPhone のロックを解除して実行する
- 対象は使える iPhone の全部。絞るときは `DEVICES=`（カンマ区切りで機種名・端末名・identifier・udid）
  例: `DEVICES="iPhone 13" ios/tools/install-devices`
- 画面には機種名と結果だけを出す。コマンドの出力は `~/.local/state/stamp-cruise/devices/logs/`
  （Team ID などを含むので共有しない）
- 失敗の文（引数の誤りの使い方・Team ID の手順を含む）は stderr、それ以外は stdout に出す

終了コード: 0 全台成功 / 2 Team ID なし・`ios/accounts.local.json` なし / 3 使える iPhone なし・端末の一覧を取得できない / 4 ビルド失敗 / 5 1 台以上のインストール失敗 / 64 引数の誤り / 1 その他の失敗

## 7 日の期限

- 無料の Apple ID の署名は約 7 日で切れる。入れ直すと新しい期限を記録する
- 記録は `~/.local/state/stamp-cruise/devices/signing.json`
- `ios/tools/check-reinstall` は、期限の 24 時間前を過ぎた端末を loop の `state/human-gates.md` に
  「実機への入れ直し」として 1 件積む（同じ機種・同じ期限は 1 件だけ）。
  `install-devices` も 1 台でも成功したら最後に同じ確認をする

## 差し替え用の環境変数

- `STAMPCRUISE_TEAM_ID`: Team ID
- `STAMPCRUISE_STATE_DIR`: 記録とログの置き場所（既定 `~/.local/state/stamp-cruise`）
- `STAMPCRUISE_NOW`: 現在時刻（時刻帯つき ISO 8601。例 `2026-12-08T09:00:00Z`）
- `STAMPCRUISE_DEVICECTL`: 既定 `xcrun devicectl`
- `STAMPCRUISE_XCODEBUILD`: 既定 `xcodebuild`
- `STAMPCRUISE_XCODEGEN`: 既定 `xcodegen`
- `STAMPCRUISE_SECURITY`: 既定 `security`

差し替えは実行ファイル 1 つのパス。

## テスト

```bash
ios/tools/test.sh
```

型チェック（`deno check`）、書式の検査（`deno fmt --check`。`devices/testdata/` は対象外）、テストを順に動かす。
書式は `deno fmt --no-config --ignore=ios/tools/devices/testdata ios/tools/devices` で直す。

外部コマンドはスタブ（`devices/testdata/`）に差し替える。実機・Apple ID は使わない。
