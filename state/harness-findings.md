# ハーネスの指摘

監査役・評価役が追記し、ハーネス PMO が処理する。書式:

```
H-<連番> | source=<audit|eval|pmo> | axis=<...> | severity=<high|mid> | status=<open|in_progress|ready_for_approval|done|rejected> | pr=<#n|-> | <要約> — 根拠: <報告ファイル#番号、source=pmo は backlog の E-xxx>
（done の行にはマージ後に merged=<sha> と effect=<ok|ng|unmeasurable|n/a> が付く）
```

## 一覧

H-001 | source=pmo | axis=consistency | severity=mid | status=in_progress | pr=- | docs/architecture.md が Sign in with Apple・Widget・Push・TestFlight・RealityKit/USDZ 前提のまま、scripts/verify/assets.sh が USDZ を検査している。architecture.md は diaries・diary_photos・pity_counters を MVP のテーブルに入れているが spec 06 では Phase 2（D-046 (PMO)）。D-015（2D のみ）・D-019・D-020 と食い違う。E-030（2D 素材）の前に 2D 画像の検査へ直す — 根拠: backlog の E-006（E-000/E-001 PdM の報告）
H-002 | source=pmo | axis=audit | severity=mid | status=open | pr=- | 監査の collect.py の direct_main_commits に基準点が無く、ハーネス導入前の初期化コミット 5 件（D-014 のブートストラップ）が毎回「重大」で再検出される。基準点は 0af26da（user 決定 2026-12-01。decisions への記録は E-P01 PdM のコミット後に PMO が行う） — 根拠: audits/2026-12-01_2100.md#提案1
H-003 | source=pmo | axis=guard | severity=mid | status=open | pr=- | bash-guard の force push 検出が grep の検索語と別引数のフラグの組み合わせで誤検出し、検索語を分割すると通る（誤検出と取り逃しの両方）。構文で判定する方式と、監査用の読み取り専用ログ検索スクリプトを検討 — 根拠: audits/2026-12-01_2100.md#提案2
H-004 | source=pmo | axis=audit | severity=mid | status=open | pr=- | collect.py の「編集したファイル」が Edit/Write だけを数え、Bash の heredoc・python の書き込みを拾わない — 根拠: audits/2026-12-01_2100.md#提案3
H-005 | source=pmo | axis=consistency | severity=mid | status=open | pr=- | 監査 SKILL.md の手順 4 のコミット対象に state/harness-findings.md があるが、docs/org.md では監査役の書き込みは audits/ だけ — 根拠: audits/2026-12-01_2100.md#提案4
H-006 | source=pmo | axis=audit | severity=mid | status=open | pr=- | 監査が開始 0〜1 分の継続中セッションを対象に含め、判定不能が増える。終了済みセッションだけを対象にする — 根拠: audits/2026-12-01_2100.md#提案5
H-007 | source=pmo | axis=process | severity=mid | status=open | pr=- | PdM が ask の直後に reply を待たず自分で決めて worker_done した。pdm SKILL.md に「ask したらターンを終えて reply を待つ」が無い。終了済み worker 宛ての reply は届かない（escalation）— 根拠: journal 2026-12-01 ハーネス実地
H-008 | source=pmo | axis=process | severity=mid | status=open | pr=- | user が state/design-mood.md（雰囲気ガイド）を追加し、画面・素材のエピック brief、PdM の受入条件、QA の visual-qa に渡すよう指示。harness/templates/epic-brief.md・qa-brief.md と pdm / pm(qa) SKILL.md の参照に足す — 根拠: user の mail（2026-12-01）
H-009 | source=pmo | axis=guard | severity=mid | status=open | pr=- | loop の commit.sh 実行時に pre-commit（gitleaks）が他の役割の未コミットの書きかけ（例: PdM 編集中の decisions.md）を一時 stash して戻す。その間に相手が書き込むと競合・取りこぼしの恐れ。commit.sh で pre-commit を指定パスだけに限るか stash させない — 根拠: journal 2026-12-01（PMO のコミット時に "[WARNING] Unstaged files detected. Stashing"）
H-010 | source=pmo | axis=process | severity=high | status=open | pr=- | docs/org.md・.claude/skills/pmo/SKILL.md・.claude/skills/pdm/SKILL.md の「user に質問をまとめて出す」「止まる条件」「監査の重大で発注を止める」を D-034（user の指示では D-023）に合わせる。Q は PMO が推奨案で決めて D-xxx (PMO, D-034 委任) に記録、user に止めて聞くのは (a)〜(d) だけ、監査の重大で止めるのは 4 種だけ。反映までは decisions.md の D-034 を優先 — 根拠: decisions.md D-034
H-011 | source=pmo | axis=process | severity=mid | status=open | pr=- | decisions.md の D 番号を並行する役割（PdM・各 PM）が同時に採番し、D-023〜D-025 が重複した。採番の仕組み（commit.sh で重複検査、または役割ごとの接頭辞）を入れる — 根拠: decisions.md D-044
H-012 | source=pmo | axis=verify | severity=high | status=open | pr=- | scripts/verify/static.sh の `gitleaks dir` が gitignore 対象も走査し、supabase start（CLI 3.4.0）が supabase/.temp/start-secrets/ に書くローカル鍵で、ローカル Supabase を起動した worktree では必ず static FAIL になる。作業ツリー検査を git ls-files -co --exclude-standard の対象だけにする（PMO 判断 A）。E-000 の QA・出荷と以後の backend エピックがこれ待ち — 根拠: backlog の E-000（Backend PM の ask）
H-013 | source=eval | axis=other | severity=mid | status=open | pr=- | metrics.py の役割分類が誤り（Codex 9 件が全て PMO、harness-pmo・harness-eval が unknown、承認判定セッションも作業として計上）。役割別の文脈・トークンが使えない — 根拠: evaluations/2026-12-01_2115.md#EV-01
H-014 | source=eval | axis=tokens | severity=mid | status=open | pr=- | マージ・CI とトークンを使った作業の対応づけが無く、tokens_per_merged_pr・ci_fail_rate が別の作業同士の比になる（窓内のマージ・CI はハーネス PR #1 のみ）。worktree・ブランチでエピック・PR に結び付けて集計する — 根拠: evaluations/2026-12-01_2115.md#EV-02
H-015 | source=eval | axis=context | severity=mid | status=open | pr=- | eval-thresholds.json の context_window_tokens 200000 が実際の窓と合わない（247,240 で圧縮 0 回）。文脈の警告判定が実態を表さない — 根拠: evaluations/2026-12-01_2115.md#EV-03
H-016 | source=eval | axis=tokens | severity=mid | status=open | pr=- | トークン合計がキャッシュ読み込みを含む累積で内訳が無い。input / cache_read / cache_creation / output を分けて記録する — 根拠: evaluations/2026-12-01_2115.md#EV-04
H-017 | source=eval | axis=context | severity=mid | status=open | pr=- | 全 Claude セッションが作業前に約 5.8 万トークンの固定文脈を持つ（無関係なプラグイン・MCP と見られる）。定期実行・worker の有効 skill・MCP を絞る検討 — 根拠: evaluations/2026-12-01_2115.md#EV-05
H-018 | source=eval | axis=context | severity=mid | status=open | pr=- | PdM がスライド画像 6 枚を main の文脈で読み全体最大のピーク（247,240）。テキスト要約を置くか subagent に逃がす — 根拠: evaluations/2026-12-01_2115.md#EV-06
H-019 | source=eval | axis=speed | severity=mid | status=open | pr=- | Codex メンバーが sandbox 内で検証（Docker・xcodebuild）と orca 通信をできず未検証で worker_done し、PM が再検証。権限昇格ごとに承認判定セッションが起動。spec に検証の分担を書くか sandbox 設定を見直す — 根拠: evaluations/2026-12-01_2115.md#EV-07
H-020 | source=eval | axis=quality | severity=mid | status=open | pr=- | metrics.py の review_must_count が orca-review の報告（runs/*/reports/）を拾わず常に 0（H-001 の must 2 件を取りこぼし）。runs は全リポ共通なのでリポで絞る — 根拠: evaluations/2026-12-01_2115.md#EV-08
H-021 | source=eval | axis=tokens | severity=mid | status=open | pr=- | collect.py が Claude の assistant 行ごとに usage を足し、1 応答が複数行に分かれると重複計上（tokens.total 等が Claude 分で約 2 倍）。message.id で重複除去する — 根拠: evaluations/2026-12-01_2115.md#EV-12
H-013 | source=pmo | axis=verify | severity=high | status=open | pr=- | scripts/verify/app.sh が xcodebuild test を -quiet で回すため、make verify-app の出力に単体テストの実行件数が出ず、E-001 受入条件 5 を QA が verify の出力だけで判定できない。件数行（Executed N tests）を残す。H-012 と同じ PR にまとめてよい。E-001 の QA がこれ待ち — 根拠: backlog の E-001（iOS PM の ask）
H-014 | source=pmo | axis=process | severity=mid | status=open | pr=- | E-000 の実地で手順と合わなかった点: (1) worker-start --worktree new-child の子 worktree のブランチが fumiyanokesinn/e-000-1 になり、pm SKILL.md の task/E-xxx-n（check-ownership.sh の引数）と合わない。メンバーが task/E-000-1 を自分で作った (2) Codex メンバーの sandbox は Docker 不可で make doctor が FAIL、DB の検証は PM が取り込み後に実行（task-spec の受入コマンドの書き方に反映が要る）(3) Supabase CLI 3.4.0 の supabase init が config.jsonc を生成し、db.sh・brief の config.toml 前提と違う（convert --to toml で対応） — 根拠: epics/E-000.progress.md「ハーネスが手順どおりに動かなかった箇所」
H-015 | source=pmo | axis=process | severity=high | status=open | pr=- | Codex メンバーの sandbox では検証が 1 つも動かない（E-001: make doctor・verify-core（sandbox_apply）・verify-app/e2e（CoreSimulator Connection refused）・verify-static（SwiftLint キャッシュ権限）・showBuildSettings（SourcePackages 権限）、E-000: Docker 不可）。メンバーは自分の実装を一度も実行できず、検証は全部 PM の sandbox 外実行に寄っている。加えて scripts/harness/check-rev.sh が sandbox のネットワーク無しで github.com を引けず失敗する。Codex の sandbox 設定（書き込み可能なキャッシュ・シミュレーター）か、メンバーを Claude にする範囲を見直す — 根拠: epics/E-001.progress.md・E-000.progress.md「ハーネスが手順どおりに動かなかった箇所」
