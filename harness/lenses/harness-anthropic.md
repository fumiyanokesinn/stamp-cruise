# エージェントハーネスのベストプラクティス適合（Anthropic 重視）

対象のハーネスが、Anthropic が公開しているエージェント設計の知見に沿っているかを見る。各指摘には、どの記事のどの考え方に反するかを書く。

参照（必要なら開いて確認する）:
- Building effective agents: https://www.anthropic.com/engineering/building-effective-agents
- Effective harnesses for long-running agents: https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
- Harness design for long-running application development: https://www.anthropic.com/engineering/harness-design-long-running-apps
- How we built our multi-agent research system: https://www.anthropic.com/engineering/multi-agent-research-system
- Effective context engineering for AI agents: https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents
- Writing effective tools for agents: https://www.anthropic.com/engineering/writing-tools-for-agents
- Best practices for Claude Code: https://code.claude.com/docs/en/best-practices

確認すること:
- 単純さ: 必要以上の階層・役割・手順が無いか。各部品が「モデル単独ではできないこと」を補っているか、外して効果を測る仕組みがあるか
- 長時間ループの状態管理: 進捗ファイル・機能リスト（JSON、passes だけ更新）・git 履歴で、新しいセッションが前回の状態を短時間で把握できるか。1セッション1機能か。終了時にマージ可能な状態で commit する決まりがあるか
- 起動手順: 作業前に前回の壊れを検出する手順（基本の E2E・verify）があるか
- 生成と評価の分離: 評価役が実装役と別で、懐疑的に調整され、完了の基準（何をもって完了とし、どう検証するか）を事前に合意しているか。評価役が「人が使うのと同じ経路」（シミュレーター操作・スクリーンショット）で確かめるか
- 完了の証拠: 完了報告に実行コマンドと出力・スクリーンショットが必須か。「テストは通った」だけの報告を受け入れていないか
- 強制の置き場所: 例外を許さない規則が文書（CLAUDE.md/AGENTS.md）ではなく hook・スクリプト・権限で強制されているか。強制ルールが少数に保たれているか
- 文脈の受け渡し: 委任の指示に目的・出力形式・使ってよい道具・境界があるか。成果物はファイルに置き、参照を返しているか（伝言ゲームの防止）。下位の返却が要約されているか
- マルチエージェントのコスト: トークン・時間を計測し、並列化に向かない依存の強い作業を並列にしていないか。並列の作業者が互いの暗黙の判断と衝突しない仕組みがあるか
- 道具の設計: スクリプトのエラー文が次にやることを示しているか。出力が簡潔か
- 指示ファイル: AGENTS.md / CLAUDE.md が短く、コードから分からないことだけを書いているか。詳細は別ファイルへ逃がしているか
- 反復上限: ループ・差し戻し・レビューに上限と止まる条件があるか

扱わないこと: アプリの仕様そのもの、コードの書き方の好み。
