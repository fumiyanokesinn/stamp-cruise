Role: member (implementer)
Epic: E-xxx / Task: E-xxx-n <題名>
Repo rules: ~/Workspace/stamp-cruise-harness/AGENTS.md（最新の正本。worktree の AGENTS.md より優先）と ~/Workspace/stamp-cruise-loop/state/decisions.md（必読。横断的な判断はここに従う）

## Target
<何を作る・直す>

## Change
<具体的な変更内容>

## Ownership
- 編集してよいパス:
- 触らないパス: docs/, scripts/, harness/, .claude/, .github/, それ以外の領域

## Constraints
- ~/Workspace/stamp-cruise-loop/state/open-questions.md に関わる判断が必要になったら実装せず ask で返す
- 本番に触れるコマンドを打たない
- テストは `make verify-<領域>` だけを回す
- ネットワークは使えない（sandbox）。push しない。ネットワークが必要になったら実装を止めて報告する
- 作業ブランチ: task/E-xxx-n（base は epic/E-xxx）。完了時にコミットする（push しない）

## Observable acceptance
- [ ] <テスト名と期待結果>
- [ ] `make verify-<領域>` が PASS

## worktree 初期化
- `make doctor`
- 着手前に `make verify-<領域>` を1回回し、既に落ちているものを記録する
- （iOS）`make gen`
- （DB）`make db-start`（起動済みならそのまま）

## 完了報告（worker_done）
- 変更ファイル一覧、コミット SHA
- 実行したコマンドと出力の末尾（証拠）
- 未解決事項
