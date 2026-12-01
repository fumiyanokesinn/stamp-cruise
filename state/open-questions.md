# 未決事項（user が決める）

D-034 以後: PdM が推奨案つきで起票した Q は、PMO が推奨案（理由が弱ければ別案）を採用して decisions.md に D-xxx（by: PMO、D-034 による委任）で記録し、ここから消す。blocked にしない。user は後から覆せる。user に聞くのは D-034 の (a)〜(d) だけ。決まったら `state/decisions.md` に記録し、ここから消す。

番号: Q-006 は使わない（旧 Q-006 の AI 予算・サービスは D-017 で決定済み、素材の画風は state/design-mood.md で決定済み）。Q-007（アプリ名、D-018）と Q-008（権限分離、D-016）は過去に使ったので欠番。


## 一覧

（なし。Q-001〜Q-005・Q-009〜Q-011 は D-036〜D-043 で決定）

- Q-012 `make install-devices` と署名期限の確認をどこに置き、誰が定期的に動かすか。`Makefile`・`scripts/` はハーネスの保護パスで ios PM のメンバーは変えられず、`state/human-gates.md` は PMO のファイル（影響: E-005）
  - A: 処理本体（端末の選択・ビルド・インストール・期限の記録と判定・human-gates への 1 件追加）は `ios/tools/` に置いて E-005 で作る。`Makefile` の `install-devices` の 1 行と、確認の定期実行（Orca automation で毎日 1 回。インストールの直後にも 1 回）の登録は H として Harness PMO が入れる。human-gates への追加は commit.sh 経由で、PMO の代わりに積む扱いとする（推奨）— ios PM の範囲で作れて、ハーネスの変更は 2 行程度で済む
  - B: 全部をハーネスの変更（`scripts/devices/` と Makefile）として Harness PMO が作る — 保護の筋は通るが、iOS のビルド設定の知識がハーネス側に入り、E-005 が H 待ちになる
  - C: 定期実行はせず、`make install-devices` が期限を表示し、PMO がループの開始時に確認して human-gates に積む — 仕組みは最小だが、PMO が動かない日は気づけない
- Q-013 実機に入れたアプリはどの Supabase につなぐか。E-002-ios の接続先はローカル（127.0.0.1）で、iPhone からは届かない。プロトタイプの完了条件「2 台の iPhone で同じ家族として押印を共有」に要る（影響: E-005, E-010, E-050）
  - A: 実機向けの Release ビルドは本番プロジェクト（kyhdwqxpxbswoocpqixa、東京）につなぎ、E-050（本番への初回反映）を家族に使ってもらう前に済ませる。シミュレーターとテストはローカルのまま（推奨）— D-042 の「本番化後も引き継ぐ」とそのまま合い、Mac の電源に左右されない
  - B: Mac のローカル Supabase に同じ Wi-Fi から LAN の IP でつなぐ — 本番反映を待たずに試せるが、Mac がスリープ・停止している間は使えず、データの引き継ぎに移行作業が要る

