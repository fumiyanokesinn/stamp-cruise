# devicectl の差し替え用データ

値は全部作り物。実機の出力をコピーしない（public リポジトリ）。

- `list-*.json`: `xcrun devicectl list devices --json-output` の形
- `lock-*.json`: `xcrun devicectl device info lockState --json-output` の形

推定の形（実物は未観察。人の確認 9(b) で確かめる）:

- wired の端末（`list-wired-1.json`）
- unavailable の端末（`list-wifi-1-unusable-1.json`）。`transportType`
  が残ると仮定している。実物に無ければ、除外の理由は「切断」ではなく「接続方法が対象外」になる
- iPad・Apple Watch の `deviceType`、未ペアリングとデベロッパモード OFF
  の端末（`list-non-iphone.json`）
