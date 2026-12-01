# stamp-cruise: RLS と RPC の防御

別の家族のアカウントでログインした相手、アプリを通さず Supabase の REST / RPC を直接叩く相手を想定して見る。

確認すること:
- 全テーブルで RLS が有効か。新しく足したテーブルに policy が無い・`using (true)` になっていないか
- ゲーム系テーブル（stamps, energy_ledger, voyages, explorations, specimens, pity_counters, daily_bonuses, family_state）にクライアントロール（anon / authenticated）からの INSERT / UPDATE / DELETE の経路が無いか
- `security definer` 関数が先頭で `is_family_member(family_id)` を確認しているか。引数の ID（routine_id, member_id, planet_id）から引いた family_id と、確認した family_id が同じものか
- `security definer` 関数に `set search_path` が付いているか
- RPC が `family_state` を FOR UPDATE でロックしてから台帳・残高を変えているか
- `client_id` の重複時に、台帳・ボーナスが二重に入らないか
- Storage のパス判定が family_id で絞られているか。署名付き URL の対象と期限
- 上の各項目に、それを判別する pgTAP テストがあるか（無ければ指摘。テストが無い防御は無いものとして扱う）

扱わないこと: UI、速度、書き方の統一。
