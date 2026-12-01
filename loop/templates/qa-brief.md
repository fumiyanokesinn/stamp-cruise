Role: qa PM
Epic: E-xxx <題名>
Skill: /pm qa を最初に読み込み、その手順に従う

## 対象
- ブランチ: epic/E-xxx
- SHA: <40桁>
- 差分範囲: main...<SHA>

## 目的
<epic-brief の目的をそのまま>

## 受入条件
<epic-brief の受入条件をそのまま>

（実装 PM の報告・経緯は渡さない）

## 返すもの（worker_done）
- 判定: PASS / FAIL
- 検証した SHA（対象と一致していること）
- `make verify` の出力末尾、`make e2e` のスクリーンショットパス
- FAIL の場合: 指摘ごとに「失敗するテスト or 再現手順」「該当箇所」
- 人の確認が必要なもの
