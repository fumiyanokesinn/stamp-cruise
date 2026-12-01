Role: qa PM
Mode: normal   # PMO が検出力の確認（E-003）で使うときだけ detection
Epic: E-xxx <題名>
Skill: /pm qa を最初に読み込み、その手順に従う

## 対象
- ブランチ: epic/E-xxx
- SHA: <40桁>
- 差分範囲: origin/main...<SHA>
- 作業ブランチ: qa/E-xxx-<SHA の先頭 8 桁>（この SHA から作る）

## 目的
<epic-brief の目的をそのまま>

## 受入条件
<epic-brief の受入条件をそのまま>

（実装 PM の報告・経緯は渡さない）

## 返すもの（worker_done）
- 判定: PASS / FAIL
- qa/E-xxx-<8桁> の HEAD SHA（push 済み。受入テストを含む）
- `make verify` の出力末尾、`make e2e` のスクリーンショットパス
- FAIL の場合: 指摘ごとに「失敗するテスト or 再現手順」「該当箇所」
- 人の確認が必要なもの
