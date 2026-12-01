Role: <backend|ios|asset|qa|release> PM
Epic: E-xxx <題名>
Skill: /pm <role> を最初に読み込み、その手順に従う

## 目的
<誰がどう困っていて、どうなれば良いか>

## 範囲
- やること:
- やらないこと:

## 受入条件
- [ ] <判別可能な条件。テストかスクリーンショットで示せるもの>

## 参照
- docs/spec.md の該当節:
- docs/architecture.md の不変条件:
- 決定済み: D-xxx
- 依存エピックの成果: <ブランチ / SHA>

## ブランチと worktree
- 作業ブランチ: epic/E-xxx（この worktree で作成。base は main）
- メンバーは `--worktree new-child` でこの worktree の子に置く

## 返すもの（worker_done）
- ブランチ名と HEAD の SHA
- `make verify-<領域>` の出力末尾
- orca-review の `$R gate` 結果と指摘件数
- スクリーンショットのパス（UI があれば）
- 未解決・人の確認が必要なもの
