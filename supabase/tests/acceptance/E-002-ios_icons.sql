-- E-002-ios 受入（QA）D-087 (1): seed のルーティンのアイコンは全部線画
-- 塗りで描かれる記号（.fill、人型の figure.*）を名前で落とす。線画に見えるかはスクリーンショットでも確かめる
begin;
create extension if not exists pgtap with schema extensions;
select plan(2);

select is((select count(*)::int from public.routines
  where family_id = '10000000-0000-4000-8000-000000000001'), 4, 'D-087: テスト家族のルーティンは 4 件');
select is_empty(
  $$select title, icon from public.routines where icon ~ '(\.fill|^figure)' or icon = ''$$,
  'D-087: 塗りのアイコンが無い');

select * from finish();
rollback;
