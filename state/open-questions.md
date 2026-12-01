# 未決事項（user が決める）

D-034 以後: PdM が推奨案つきで起票した Q は、PMO が推奨案（理由が弱ければ別案）を採用して decisions.md に D-xxx（by: PMO、D-034 による委任）で記録し、ここから消す。blocked にしない。user は後から覆せる。user に聞くのは D-034 の (a)〜(d) だけ。決まったら `state/decisions.md` に記録し、ここから消す。

番号: Q-006 は使わない（旧 Q-006 の AI 予算・サービスは D-017 で決定済み、素材の画風は state/design-mood.md で決定済み）。Q-007（アプリ名、D-018）と Q-008（権限分離、D-016）は過去に使ったので欠番。


## 一覧

（なし。Q-001〜Q-005・Q-009〜Q-011 は D-036〜D-043、Q-012・Q-013 は D-048・D-049、Q-014〜Q-016 は D-052〜D-054、Q-017 は D-056 (user)、Q-018・Q-019 は D-058・D-059 (PMO, D-057 委任) で決定）

## 強制層の適用（D-034 (a)。user の D 行が要る。PMO は user 名義で書かない）

- Q-020 強制層のハーネス PR を、次の SHA で適用してよいか（approve.sh は D 行に H 番号と SHA があることを要求する。旧 SHA への決定 D-056・D-402/D-055 は main 取り込みで SHA が変わったため使えない）
  - A: 3 本とも適用する（推奨）— H-016 PR #6 `1d9f564e9447997424dd7c6ddca8c848ac45e3ce`（D-056 の 513746ce に main を取り込んだだけ）、H-027 PR #2 `85e3732e750237fd3205cb2d05140dad46db8bc5`（D-058 (PMO)）、H-025 PR #10 `361feeb7564009fe02a0987855c2157e0257420d`（D-059 (PMO)）。#2・#10 は出荷時に main 取り込みで SHA が変わるので、そのときは PMO がもう一度ここに SHA を足す
  - B: H-016（#6）だけ適用する — 素材生成（E-030-trial・E-031・E-032）は進むが、並列化の手順と CI の CLI 版固定は入らない
  - 回答は decisions.md に「D-xxx (user): H-016 1d9f564e… を適用」のように H 番号と SHA を書く（user 本人か、user の発言を受けた PdM）
- Q-021 H-054 PR #14（b03ff556、`b03ff556c45aa8503532960068b7d74badf3ecae`。H-001・H-030 の main を取り込み済み）を適用してよいか。強制層 scripts/release/ship.sh に触れる。CI の core（macOS）が GitHub の容量不足でランナー未割当のまま cancelled になると（直近 30 run 中 4 回）、ship.sh が exit 10 で出荷を止める。そのとき失敗ジョブを 1 回だけ再実行して判定し直す。実失敗・途中 cancel は再実行しない
  - A: 適用する（推奨）— 未割当による出荷停止と PMO の手作業での再実行がなくなる。再実行は 1 回に限っており、検証を弱めない（ci-success の判定は残る）
  - B: 適用しない — 今までどおり PMO が手で `gh run rerun --failed` して ship.sh を出し直す
  - 回答は decisions.md に「D-xxx (user): H-054 b03ff556 を適用」の形で書く
