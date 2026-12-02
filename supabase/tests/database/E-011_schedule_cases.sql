-- E-011-be-1: 例の表（D-143・D-204 (f)）の全件を private.is_scheduled で確かめる（条件 12。F-0828）
-- 表は supabase/tests/database/E-011_schedule_cases.json。swift test も同じファイルを読む。
-- 読めないと \set が空になり、下の cast で落ちる。日付は表の値を渡す（今日の日付に頼らない）
begin;
create extension if not exists pgtap with schema extensions;

\set cases `cat ../database/E-011_schedule_cases.json`

create temp table schedule_cases on commit drop as
select t.ord, t.c ->> 'name' as name, t.c -> 'rule' as rule, t.c -> 'checks' as checks
from jsonb_array_elements(:'cases'::jsonb) with ordinality as t (c, ord);

select plan(
  7
  + (select count(*)::integer from schedule_cases s, jsonb_array_elements(s.checks) k)
);

-- 表そのものの形と下限（件数は作成時の値。減らしたら落ちる）
select cmp_ok((select count(*) from schedule_cases), '>=', 60::bigint, 'cases: at least 60 cases');
select cmp_ok(
  (select count(*) from schedule_cases s, jsonb_array_elements(s.checks) k), '>=', 850::bigint,
  'cases: at least 850 checks'
);
select is(
  (select count(*) from schedule_cases where name is null or rule is null or jsonb_typeof(checks) <> 'array'),
  0::bigint, 'cases: every case has name, rule and checks'
);
select is(
  (select count(*) - count(distinct name) from schedule_cases), 0::bigint, 'cases: case names are unique'
);
-- どの例も、予定日と予定日でない日の両方を持つ（常に true／false を返す実装を通さない）
select is(
  (select count(*) from schedule_cases s
   where not exists (select 1 from jsonb_array_elements(s.checks) k where (k ->> 'scheduled')::boolean)
      or not exists (select 1 from jsonb_array_elements(s.checks) k where not (k ->> 'scheduled')::boolean)),
  0::bigint, 'cases: every case has both scheduled and unscheduled dates'
);
-- 条件 8〜10 の境界（月末・閏年・第 5 週・最後の◯曜日・週の始まり・interval・until・count・start_date が合わない）
select is(
  (select array_agg(p order by p) from unnest(array[
      'once:', 'daily interval 3', 'weekly 毎週 水', 'weekly 平日', 'weekly 2 週間ごとの 月・水・金',
      'weekly start_date が火曜', 'monthly 毎月 2 日', 'monthly 毎月 第 1 水曜日', 'monthly 毎月 最後の水曜日',
      'monthly 3 か月ごとの 15 日', 'yearly 毎年 12 月 2 日', 'anytime:',
      'monthly start_date が規則に合わない', 'yearly start_date が規則に合わない',
      'monthly 毎月 31 日', 'monthly 毎月 30 日', 'monthly 毎月 29 日',
      'yearly 毎年 2 月 29 日', 'monthly 毎月 第 5 水曜日', 'monthly 毎月 最後の金曜日',
      'weekly 2 週間ごとの 日・月（start 水曜', 'weekly 2 週間ごとの 日・月（start が日曜',
      'monthly 2 か月ごと 15 日', 'yearly 2 年ごと 12 月 2 日', 'monthly 99 か月ごと',
      'until: until の日は出て翌日から出ない', 'until = start_date', 'count 3 daily:',
      'count 3 monthly 31 日（start 12 月', 'count 3 weekly 毎週 水（start 火曜',
      'count 2 monthly 第 5 水曜日', 'count 2 monthly 最後の金曜日'
    ]) p
   where not exists (select 1 from schedule_cases s where s.name like p || '%')),
  null::text[], 'cases: every boundary of conditions 8-10 has a case'
);
-- 表の規則は整えた形そのもの（normalize_rule が通り、値を変えない）
select is(
  (select count(*) from schedule_cases s where private.normalize_rule(s.rule) is distinct from s.rule),
  0::bigint, 'cases: every rule is already in normalized form'
);

-- 例の全件
select is(
  private.is_scheduled(s.rule, (k ->> 'date')::date),
  (k ->> 'scheduled')::boolean,
  s.name || ' @ ' || (k ->> 'date')
)
from schedule_cases s, jsonb_array_elements(s.checks) k
order by s.ord, k ->> 'date';

select * from finish();
rollback;
