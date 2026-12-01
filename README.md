# スタンプクルーズ ～まいにち宇宙日和～

家族で日々の習慣を達成し、スタンプを集めて宇宙を航海する iOS アプリ（個人・家族利用）。

- 仕様: `docs/spec.md`
- 構成: `docs/architecture.md`
- 開発組織とループ: `docs/org.md`（PMO → PdM / PM → メンバー。Orca・Claude Code・Codex）
- エージェント向けルール: `AGENTS.md`

```bash
make doctor   # 必要ツール
make verify   # 合格判定
```

ループの起動: Orca でこのリポジトリのメイン worktree に Claude Code を開き、`/pmo`。
