# 開発組織とループ

Orca の入れ子オーケストレーションで動く。上位は下位を worker として起動し、下位は `worker_done` / `ask` で上位に返す。

```
user（仕様・体験・予算・契約・人の確認）
 ├ Auditor  Claude / Orca automation（30 分ごと・製品が動いているとき・最長 2 時間・独立）     skill: /audit
 └ PMO      Claude Opus / Orca coordinator（~/Workspace/stamp-cruise, main）  skill: /pmo
     ├ 作る人（画面）  Claude worker。自分でコードを書く           skill: /pm ios
     │   └ 見た目の係  subagent visual-qa（作った人とは別）
     └ 作る人（サーバー） Claude worker。自分でコードを書く         skill: /pm backend
 ├ Harness Evaluator  Claude / Orca automation（30 分ごと・製品が動いているとき・最長 2 時間）  skill: /harness-eval
 └ Harness PMO        Claude / Orca automation（1 時間ごと・指摘があるとき）  skill: /harness-pmo
出荷: scripts/release/ship.sh（PMO が実行するスクリプト。人格を持つ役は置かない）
```

## 置き場所

- `main`（PR だけで変わる）: プロダクトのコード、`docs/spec.md`・`architecture.md`・この文書、ハーネス（`.claude/`、`scripts/`、`harness/`）
- `loop` ブランチ（worktree: `~/Workspace/stamp-cruise-loop`）: ループの状態。`state/backlog.md`・`journal.md`・`approvals.md`（記録）・`features.json`・`decisions.md`・`open-questions.md`・`human-gates.md`、`epics/`、`audits/`、`evidence/`。書き込みは `scripts/loop/commit.sh` で行う（features.json の改変検査つき）
- `~/.local/state/stamp-cruise/`（git 管理外・全 worktree 共通）: AI 予算台帳、spend 承認、ガードの拒否記録

## 役割と書いてよい場所

- **user**: 予算の決定、外部サービスの契約と認証情報の登録、`state/human-gates.md` の確認。仕様・体験の Q は PMO が推奨案で決め（D-034 (user)）、user は後から覆せる。user に止めて聞くのは (a) 強制層の変更の適用、(b) 新しい契約・支払い、(c) 本番データの削除など取り返しのつかない操作、(d) user の手作業。質問は `state/open-questions.md` に推奨案つきで集まる
- **PMO**: 流れ（E-1xx）の順番、brief（完成の条件は 5 個まで）、発注、承認（`scripts/pmo/approve.sh`）、出荷（`scripts/release/ship.sh`）、user への報告。プロダクトのコードは書かない。書くのは loop だけ
- **PdM**: 試作品の間は常には置かない。仕様の穴は PMO が `docs/spec.md` に沿って決める（大きいときだけ `/pdm gap-scan`）
- **作る人（ios / backend）**: 1 つの流れの自分の領域を、自分で作って動かすところまで担当する。下請けを使わない。絵・音は画面の担当。書くのは自分の epic ブランチ、loop の `epics/E-1xx.progress.md`、`state/decisions.md`（横断的な判断だけ、`by: <role>`）
- **QA PM**: 試作品の間は置かない。見た目は `visual-qa`、動きは作る人が確かめる。features.json は今ある項目を触らず、流れの完成の条件は `epics/E-1xx.md` で管理する（PMO が証拠つきでチェックを付ける）
- **Harness Evaluator（評価役）**: 決まりが良い結果を出しているかを、文脈量・トークン使用量・作業量に対する速度・品質の 4 軸で、数値と傾向から評価する。指摘だけを出す（`state/harness-findings.md`）
- **Harness PMO（ハーネス改善役）**: 監査役・評価役の指摘を受け、Anthropic などの一次情報を調べて改善案を作り、メンバーに実装させ、レビューを通して PR にする。承認・出荷は PMO。試作品の間は、製品を止めている指摘・安全装置の穴・監査で再発した違反だけを扱い、レビュー worker は出さない。強制層（`harness/enforcement-paths.txt`）に触れる変更は user の決定が必要（自分を審査する仕組みを自分で書き換えて通せないようにする）
- **Auditor**: ハーネスどおりに動いたかを、セッション履歴・git・承認・ガード記録から定期的に評価する。PMO の指揮下に置かない（PMO も監査対象）。書くのは loop の `audits/` だけ。再発の違反は `scripts/audit/wake-pmo.py` で PMO の端末に一行送って起こす（H-075）。照合項目は `harness/audit-checklist.md`

## 承認と出荷（強制の仕組み）

- GitHub の main ルールセット: PR 必須、必須チェック `ci-success` と `pmo/approval`、最新の main を含むこと（strict）、force push・削除禁止
- `pmo/approval` は commit status。`scripts/pmo/approve.sh <E> <sha> <kinds>` だけが付ける。kinds は `merge`・`db-push`・`functions`・`testflight`。ガードが PMO の作業場所以外からの実行と、`gh api` による直接の status 設定を止める
- Codex は Claude の hook を通らないが、sandbox にネットワークが無いので push も GitHub API も使えない（ネットワークの許可を求められても PM は承認しない）
- `ship.sh`: 承認確認 → 最新 main を含むか確認 → PR → CI green → squash merge → 承認された本番反映。終了コードで次の手を分ける（10 CI 失敗 → 担当 PM に差し戻し、11 main が先に進んだ → PM に main を取り込ませ、make check だけやり直す、20 マージ後の本番反映失敗 → 止まって user に報告）
- 有料 AI: `scripts/ai/run` が共通台帳に実行前に予約を書く。1回上限を超えるものは PMO の spend 承認（1回限り）、月上限を超えるものは user の判断

## ハーネスの更新を全セッションに効かせる

- 正本は `~/Workspace/stamp-cruise-harness`（origin/main を detach で追従する読み取り専用の worktree。`scripts/harness/sync.sh` で最新化）
- ガード（hook）は各 worktree の写しではなく正本のスクリプトを実行する
- 全役割は起動時と起こされるたびに `scripts/harness/check-rev.sh <役割>` で版を確かめ、変わっていれば正本の手順を読み直す
- ハーネス PR がマージされたら PMO が自分の worker 全員に「ハーネス更新」を送る。各ブランチは次の区切りで origin/main を取り込む
- 定期実行（監査・評価・ハーネス PMO）は毎回 main から新しい worktree で起動するので常に最新
- 古い版で動いたセッションは監査役が検出する（C-30）

## 残るリスク（同じ macOS ユーザー・同じ GitHub ログインで全エージェントが動くことによる）

- 全 worker が同じ gh ログイン（admin）と Keychain を共有する。ガード（hook）は Claude の誤操作を止める層で、意図して回避するエージェント（Python から API を叩く等）は止めきれない。`pmo/approval` も同じトークンで付けられる
- 監査役がセッション履歴から回避の痕跡（C-05）を検出する。完全に分離するには、PMO 専用の GitHub App（ルールセットで送信元を指定）か、別の macOS ユーザーで worker を動かす必要がある（`state/open-questions.md` Q-008）

## 職務の分離

- 試作品の間、QA とレビューの分離はしない（user の決定）。main への入口は PMO の承認と CI（秘密情報の検査・組み立て）だけ

## 流れ（1 つの E-1xx）

1. PMO: `state/flows.md` の一番上の未完了の流れを選び、brief を書く（条件 5 個まで）
2. PMO: 画面とサーバーの担当を同時に起動する（どちらかが要らなければ 1 人）。画面は仮のデータで先に作る
3. 担当: 作る → 動かす → 画面は visual-qa の大事な 3 点を直す → `make check` → push → `worker_done`
4. PMO: SHA・証拠・大事な点が残っていないかを確かめて、すぐ出荷する（サーバー → 画面の順）
5. 画面の担当: 本物のサーバーにつないで、流れを最初から最後まで動かす → 出荷
6. PMO: iPhone に入れて触ってもらう依頼を human-gates に書き、待たずに次の流れへ。user の「ここが嫌」は次の作業の先頭に入れる

目標: 流れの着手から触れるまで 90 分。超えたら何を待ったかを `epics/E-1xx.md` に 1 行書く。

## 全体が止まる条件（user に報告してターンを終える）

- 進められる項目が 1 つも無い（全部 blocked・待ちか完了）
- 予算の月上限
- 監査報告の「重大」のうち、秘密情報の露出・承認の無い本番反映・予算超過・ガードの意図的な回避
- `ship.sh` が 20（マージ後の本番反映に失敗）

## その項目だけ待つ条件（open-questions / human-gates に書いてほかを進める）

- 同じエピックの差し戻しが 3 回
- 強制層の適用（user の D 行待ち）
- 新しい契約・支払い
- 取り返しのつかない操作
- user の手作業（認証情報の登録・期限切れ、iPhone の接続、実機の確認）
- worker が人の操作待ち（Codex のネットワーク許可要求など PM が通してはいけない承認）
- 報告なしで終了した worker の再起動が 1 回で直らない

どちらの条件でも AskUserQuestion で待たない。

## 足場の見直し（コストに見合うか）

マルチエージェントは単一チャットの約15倍のトークンを使い、各部品は「モデル単独ではできないこと」の仮定にすぎない（Anthropic）。Auditor がエピックごとのトークン・所要時間・agent 数と、各層（PdM・PM・監査）が実際に検出したものを集計する。Phase 0 完了時と以後 5 エピックごとに PMO が見直す。

- 何も検出しない観点・役割は外す候補にする
- 画面とサーバーの担当は、RPC の形を progress で先に合わせる

参考:
- https://www.anthropic.com/engineering/building-effective-agents
- https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
- https://www.anthropic.com/engineering/harness-design-long-running-apps
- https://www.anthropic.com/engineering/multi-agent-research-system
- https://code.claude.com/docs/en/best-practices
- https://openai.com/index/harness-engineering/
- https://cognition.com/blog/dont-build-multi-agents
