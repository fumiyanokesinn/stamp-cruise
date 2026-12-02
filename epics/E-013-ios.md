Role: ios PM
Epic: E-013-ios スタンプ帳と週の振り返り（画面）
Skill: /pm ios を最初に読み込み、その手順に従う

## 目的
続けてきたことを責めずに見返せる

## 範囲
- やること: 完成図 06・07。月カレンダー、担当フィルター、日と月の達成、前週のカードをめくる振り返り（スキップ可）
- やらないこと: 日記、順位付け

## 受入条件
（PdM が確定する）

## 参照
- 目標の見た目: 完成図 https://claude.ai/artifact/8HfeWCfXKDdu8HHxT1L9RJ （D-074 (user)。絵と見本の名前・数字は仮）、state/design-mood.md、main の docs/slides/
- 範囲: decisions.md D-066 (user)・D-067 (PMO)。番号は D-047 (PMO)、メンバーは D-051、検証は変更領域だけ D-091、止まらない決まり D-093
- 契約: E-013-be。依存: E-012-ios

## 進め方
- 触るファイルが重ならないタスクに分け、同じ wave で最大 4 本。横断の判断は先に decisions.md へ

## ブランチと worktree
- 作業ブランチ: epic/E-013-ios。完了報告の直前に origin/main を取り込んで push。メンバーは `--worktree new-child`

## 返すもの（worker_done）
- HEAD の SHA、変更領域の検証の末尾、orca-review の gate、残った must と見送りの一覧、スクリーンショット、人の確認が要るもの
