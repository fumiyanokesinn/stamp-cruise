# 開発組織とループ

Orca の入れ子オーケストレーションで動く。上位は下位を worker として起動し、下位は `worker_done` / `ask` で上位に返す。

```
user（仕様・体験・予算・契約・人の確認）
 ├ Auditor  Claude / Orca automation（30 分ごと・動きがあるとき・独立）     skill: /audit
 └ PMO      Claude Opus / Orca coordinator（~/Workspace/stamp-cruise, main）  skill: /pmo
     ├ PdM        Claude worker（仕様の穴・受入条件）          skill: /pdm
     ├ Backend PM Claude worker（epic worktree）              skill: /pm backend
     ├ iOS PM     Claude worker                               skill: /pm ios
     ├ Asset PM   Claude worker                               skill: /pm asset
     └ QA PM      Claude worker（独立検証）                    skill: /pm qa
 ├ Harness Evaluator  Claude / Orca automation（30 分ごと・動きがあるとき）  skill: /harness-eval
 └ Harness PMO        Claude / Orca automation（1 時間ごと・指摘があるとき）  skill: /harness-pmo
          └ メンバー: Codex worker（実装。枠切れ時は Claude worker）/ orca-review の観点レビュー worker / subagent（rls-attacker, visual-qa）
出荷: scripts/release/ship.sh（PMO が実行するスクリプト。人格を持つ役は置かない）
```

## 置き場所

- `main`（PR だけで変わる）: プロダクトのコード、`docs/spec.md`・`architecture.md`・この文書、ハーネス（`.claude/`、`scripts/`、`harness/`）
- `loop` ブランチ（worktree: `~/Workspace/stamp-cruise-loop`）: ループの状態。`state/backlog.md`・`journal.md`・`approvals.md`（記録）・`features.json`・`decisions.md`・`open-questions.md`・`human-gates.md`、`epics/`、`audits/`、`evidence/`。書き込みは `scripts/loop/commit.sh` で行う（features.json の改変検査つき）。`state/decisions.md` の追記だけは `scripts/loop/decide.sh "<by>" "<本文>"`（採番・追記・コミットをロックの中で行う。直接編集しない）
- `~/.local/state/stamp-cruise/`（git 管理外・全 worktree 共通）: AI 予算台帳、spend 承認、ガードの拒否記録

## 役割と書いてよい場所

- **user**: 予算の決定、外部サービスの契約と認証情報の登録、`state/human-gates.md` の確認。仕様・体験の Q は PMO が推奨案で決め（D-034 (user)）、user は後から覆せる。user に止めて聞くのは (a) 強制層の変更の適用、(b) 新しい契約・支払い、(c) 本番データの削除など取り返しのつかない操作、(d) user の手作業。質問は `state/open-questions.md` に推奨案つきで集まる
- **PMO**: バックログの優先順位、エピックの発注、承認（`scripts/pmo/approve.sh`）、出荷（`scripts/release/ship.sh`）、user への報告。プロダクトのコードは書かない。書くのは loop だけ
- **PdM**: 仕様の穴・矛盾・曖昧さの洗い出し。小さく可逆なものは provisional で仮決定し、体験・設計原則・データの不可逆性に関わるものは推奨案つきの Q にする（PMO が推奨案で決める。user に止めて聞くのは D-034 の (a)〜(d) だけ）。エピック着手前に受入条件と検証方法を決める（実装役と評価役の事前合意）。書くのは loop だけ
- **Backend / iOS / Asset PM**: エピックをタスクに分け、メンバーに実装させ、取り込み・検証・レビューまで終えて PMO に返す。1エピックの担当 PM は1人（領域をまたぐエピックは PMO が領域ごとに分けて順に出す）。書くのは自分の epic ブランチと、loop の `epics/E-xxx.progress.md`、`state/decisions.md`（そのエピック内の横断的な実装判断。追記は `scripts/loop/decide.sh "<role> PM" "<本文>"` で行う）
- **QA PM**: 実装に関わらない評価役。epic の SHA から `qa/E-xxx-<SHA 先頭 8 桁>` ブランチを作り、受入条件から自分で受入テスト（`supabase/tests/acceptance/`、`ios/StampCruiseAcceptanceTests/`）を書いて、シミュレーターでアプリを操作して確かめる。製品コードは直さない。PASS なら `qa/E-xxx-<8桁>` を push し、その HEAD が出荷候補になる。features.json の `passes` と証拠（`evidence/E-xxx/`）を書けるのは QA PM だけ
- **Harness Evaluator（評価役）**: 決まりが良い結果を出しているかを、文脈量・トークン使用量・作業量に対する速度・品質の 4 軸で、数値と傾向から評価する。指摘だけを出す（`state/harness-findings.md`）
- **Harness PMO（ハーネス改善役）**: 監査役・評価役の指摘を受け、Anthropic などの一次情報を調べて改善案を作り、メンバーに実装させ、レビューを通して PR にする。承認・出荷は PMO。強制層（`harness/enforcement-paths.txt`）に触れる変更は user の決定が必要（自分を審査する仕組みを自分で書き換えて通せないようにする）
- **Auditor**: ハーネスどおりに動いたかを、セッション履歴・git・承認・ガード記録から定期的に評価する。PMO の指揮下に置かない（PMO も監査対象）。書くのは loop の `audits/` だけ。照合項目は `harness/audit-checklist.md`

## 承認と出荷（強制の仕組み）

- GitHub の main ルールセット: PR 必須、必須チェック `ci-success` と `pmo/approval`、最新の main を含むこと（strict）、force push・削除禁止
- `pmo/approval` は commit status。`scripts/pmo/approve.sh <E> <sha> <kinds>` だけが付ける。kinds は `merge`・`db-push`・`functions`・`testflight`。ガードが PMO の作業場所以外からの実行と、`gh api` による直接の status 設定を止める
- Codex は Claude の hook を通らないが、sandbox にネットワークが無いので push も GitHub API も使えない（ネットワークの許可を求められても PM は承認しない）
- `ship.sh`: 承認確認 → 最新 main を含むか確認 → PR → CI green → squash merge → 承認された本番反映。終了コードで次の手を分ける（10 CI 失敗 → 担当 PM に差し戻し、11 main が先に進んだ → PM に main を取り込ませて QA から、20 マージ後の本番反映失敗 → 止まって user に報告）
- 有料 AI: `scripts/ai/run` が共通台帳に実行前に予約を書く。1回上限を超えるものは PMO の spend 承認（1回限り）、月上限を超えるものは user の判断

## ハーネスの更新を全セッションに効かせる

- 正本は `~/Workspace/stamp-cruise-harness`（origin/main を detach で追従する読み取り専用の worktree。`scripts/harness/sync.sh` で最新化）
- ガード（hook）は各 worktree の写しではなく正本のスクリプトを実行する
- 全役割は起動時と起こされるたびに `scripts/harness/check-rev.sh <役割>` で版を確かめ、変わっていれば正本の手順を読み直す
- ハーネス PR がマージされたら PMO が自分の worker 全員に「ハーネス更新」を送り、PM は自分のメンバーに転送する。各ブランチは次の区切りで origin/main を取り込む
- 定期実行（監査・評価・ハーネス PMO）は毎回 main から新しい worktree で起動するので常に最新
- 古い版で動いたセッションは監査役が検出する（C-30）

## 残るリスク（同じ macOS ユーザー・同じ GitHub ログインで全エージェントが動くことによる）

- 全 worker が同じ gh ログイン（admin）と Keychain を共有する。ガード（hook）は Claude の誤操作を止める層で、意図して回避するエージェント（Python から API を叩く等）は止めきれない。`pmo/approval` も同じトークンで付けられる
- Codex のコードは PM が sandbox の外で `make verify` として実行する。`check-ownership.sh` で検証の仕組みの書き換えは先に止めるが、テストコード自体は実行される
- 監査役がセッション履歴から回避の痕跡（C-05）を検出する。完全に分離するには、PMO 専用の GitHub App（ルールセットで送信元を指定）か、別の macOS ユーザーで worker を動かす必要がある（`state/open-questions.md` Q-008）

## 職務の分離

- 実装した PM は PASS を出せない。PASS を出せるのは QA PM だけ
- QA PM に渡すのは目的・受入条件・SHA だけ。実装 PM の報告文や経緯は渡さない
- orca-review の反証役には指摘とコードだけを渡す

## 流れ（1エピック）

1. PMO: 最新の main と loop を取り込み、main の CI と最新の監査を確認。`state/backlog.md` から着手できる最上位のエピックを選ぶ
2. PdM: 受入条件と検証方法を確定し、features.json に項目を足す。穴の Q は PMO が推奨案で決め、D-034 の (a)〜(d) に当たる Q だけ blocked
3. 担当 PM: タスクに分け、Codex に実装させ、epic ブランチに取り込み、`make verify` と orca-review を通して push → `worker_done`
4. PMO: 報告の SHA で `make verify` を自分で再実行 → QA PM を起動
5. QA PM: 受入テストとシミュレーター操作で判定 → PASS なら `qa/E-xxx-<8桁>` を push、features と証拠を loop に記録
6. PMO: `approve.sh` → `ship.sh` → 結果で次へ（終了コードごとの対応は上のとおり）
7. PMO: backlog・journal を更新、人の確認が要るものを human-gates に積む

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

マルチエージェントは単一チャットの約15倍のトークンを使い、各部品は「モデル単独ではできないこと」の仮定にすぎない（Anthropic）。Auditor がエピックごとのトークン・所要時間・agent 数と、各層（PdM・QA・orca-review・PMO の再検証）が実際に検出したものを集計する。Phase 0 完了時と以後 5 エピックごとに PMO が見直す。

- 小さなエピック（1領域・タスク1〜2個）は PM を挟まず、PMO が直接メンバーを起動してよい。QA と承認は省かない
- 何も検出しない観点・役割は外す候補にする
- 並列のメンバーは互いの判断を知らない。横断的な判断は PM が先に決めて `scripts/loop/decide.sh` で `state/decisions.md` に記録し、全 Task spec で読ませる

参考:
- https://www.anthropic.com/engineering/building-effective-agents
- https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
- https://www.anthropic.com/engineering/harness-design-long-running-apps
- https://www.anthropic.com/engineering/multi-agent-research-system
- https://code.claude.com/docs/en/best-practices
- https://openai.com/index/harness-engineering/
- https://cognition.com/blog/dont-build-multi-agents
