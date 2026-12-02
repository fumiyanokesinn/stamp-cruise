-- E-011-be-1: 繰り返し規則の検査（条件 3。F-0822）。private.normalize_rule の拒否と境界を detail まで確かめる
-- （D-204 (d)。SC021 の detail は rule → freq → interval → weekdays → month_day → week_of_month → weekday →
-- month → start_date → until → count → combination の順で最初の 1 つ）。
-- time_of_day の値の検査（RPC の SC022）は E-011-be-2。ここでは列の check（23514）だけ
begin;
create extension if not exists pgtap with schema extensions;

-- 結果を 'ok'（通る）か detail（SC021 invalid_rule）で返す。ほかのエラーは SQLSTATE:メッセージ
create function pg_temp.rule_result(p_rule jsonb) returns text
language plpgsql
as $$
declare
  v_detail text;
begin
  perform private.normalize_rule(p_rule);
  return 'ok';
exception
  when others then
    get stacked diagnostics v_detail = pg_exception_detail;
    if sqlstate = 'SC021' and sqlerrm = 'invalid_rule' then
      return v_detail;
    end if;
    return sqlstate || ':' || sqlerrm;
end;
$$;

-- 各 freq の最小の正しい規則（start_date 2026-12-02 は水曜）
create temp table bases (k text primary key, r jsonb) on commit drop;
insert into bases values
  ('once', '{"freq":"once","interval":1,"start_date":"2026-12-02"}'),
  ('daily', '{"freq":"daily","interval":1,"start_date":"2026-12-02"}'),
  ('weekly', '{"freq":"weekly","interval":1,"weekdays":[3],"start_date":"2026-12-02"}'),
  ('monthly', '{"freq":"monthly","interval":1,"month_day":2,"start_date":"2026-12-02"}'),
  ('nth', '{"freq":"monthly","interval":1,"week_of_month":1,"weekday":3,"start_date":"2026-12-02"}'),
  ('yearly', '{"freq":"yearly","interval":1,"month":12,"month_day":2,"start_date":"2026-12-02"}'),
  ('anytime', '{"freq":"anytime","interval":1,"start_date":"2026-12-02"}');
create function pg_temp.b(p_key text) returns jsonb language sql as $$ select r from bases where k = p_key $$;

create temp table rule_cases (name text, rule jsonb, expected text) on commit drop;
insert into rule_cases values
  -- 通る（境界の内側）
  ('ok: once', pg_temp.b('once'), 'ok'),
  ('ok: daily', pg_temp.b('daily'), 'ok'),
  ('ok: weekly', pg_temp.b('weekly'), 'ok'),
  ('ok: monthly 日', pg_temp.b('monthly'), 'ok'),
  ('ok: monthly 第 N 曜日', pg_temp.b('nth'), 'ok'),
  ('ok: yearly', pg_temp.b('yearly'), 'ok'),
  ('ok: anytime', pg_temp.b('anytime'), 'ok'),
  ('ok: interval 99', pg_temp.b('daily') || '{"interval":99}', 'ok'),
  ('ok: interval 1', pg_temp.b('daily') || '{"interval":1}', 'ok'),
  ('ok: 使わない項目を明示的な null で送る', pg_temp.b('daily') || '{"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"until":null,"count":null}', 'ok'),
  ('ok: weekdays 全曜日・順不同', pg_temp.b('weekly') || '{"weekdays":[7,1,6,2,5,3,4]}', 'ok'),
  ('ok: month_day 1', pg_temp.b('monthly') || '{"month_day":1}', 'ok'),
  ('ok: month_day 31', pg_temp.b('monthly') || '{"month_day":31}', 'ok'),
  ('ok: week_of_month 5', pg_temp.b('nth') || '{"week_of_month":5}', 'ok'),
  ('ok: week_of_month -1', pg_temp.b('nth') || '{"week_of_month":-1}', 'ok'),
  ('ok: weekday 1', pg_temp.b('nth') || '{"weekday":1}', 'ok'),
  ('ok: weekday 7', pg_temp.b('nth') || '{"weekday":7}', 'ok'),
  ('ok: yearly 2 月 29 日', pg_temp.b('yearly') || '{"month":2,"month_day":29}', 'ok'),
  ('ok: yearly 4 月 30 日', pg_temp.b('yearly') || '{"month":4,"month_day":30}', 'ok'),
  ('ok: yearly 12 月 31 日', pg_temp.b('yearly') || '{"month":12,"month_day":31}', 'ok'),
  ('ok: yearly month 1', pg_temp.b('yearly') || '{"month":1}', 'ok'),
  ('ok: start_date 2000-01-01', pg_temp.b('daily') || '{"start_date":"2000-01-01"}', 'ok'),
  ('ok: start_date 2099-12-31', pg_temp.b('daily') || '{"start_date":"2099-12-31"}', 'ok'),
  ('ok: until = start_date', pg_temp.b('daily') || '{"until":"2026-12-02"}', 'ok'),
  ('ok: until 2099-12-31', pg_temp.b('daily') || '{"until":"2099-12-31"}', 'ok'),
  ('ok: count 1', pg_temp.b('daily') || '{"count":1}', 'ok'),
  ('ok: count 999', pg_temp.b('daily') || '{"count":999}', 'ok'),
  ('ok: 閏日の start_date', pg_temp.b('daily') || '{"start_date":"2028-02-29"}', 'ok'),
  -- rule（object でない・知らないキー）
  ('rule: 配列', '[]', 'rule'),
  ('rule: 文字列', '"daily"', 'rule'),
  ('rule: 数', '1', 'rule'),
  ('rule: JSON null', 'null', 'rule'),
  ('rule: SQL null', null, 'rule'),
  ('rule: 空の object（freq なしは freq）', '{}', 'freq'),
  ('rule: 知らないキー', pg_temp.b('daily') || '{"foo":1}', 'rule'),
  ('rule: 知らないキー（null でも）', pg_temp.b('daily') || '{"color":null}', 'rule'),
  ('rule: 知らないキーと freq の不正が重なると rule', '{"freq":"hourly","interval":0,"foo":1}', 'rule'),
  -- freq
  ('freq: 6 種以外', pg_temp.b('daily') || '{"freq":"hourly"}', 'freq'),
  ('freq: 大文字', pg_temp.b('daily') || '{"freq":"DAILY"}', 'freq'),
  ('freq: 空文字', pg_temp.b('daily') || '{"freq":""}', 'freq'),
  ('freq: 数', pg_temp.b('daily') || '{"freq":1}', 'freq'),
  ('freq: null', pg_temp.b('daily') || '{"freq":null}', 'freq'),
  ('freq: キーなし', pg_temp.b('daily') - 'freq', 'freq'),
  ('freq: freq と interval が重なると freq', pg_temp.b('daily') || '{"freq":"x","interval":0}', 'freq'),
  -- interval
  ('interval: 0', pg_temp.b('daily') || '{"interval":0}', 'interval'),
  ('interval: 100', pg_temp.b('daily') || '{"interval":100}', 'interval'),
  ('interval: -1', pg_temp.b('daily') || '{"interval":-1}', 'interval'),
  ('interval: null', pg_temp.b('daily') || '{"interval":null}', 'interval'),
  ('interval: キーなし', pg_temp.b('daily') - 'interval', 'interval'),
  ('interval: 文字列', pg_temp.b('daily') || '{"interval":"1"}', 'interval'),
  ('interval: 小数', pg_temp.b('daily') || '{"interval":1.5}', 'interval'),
  ('interval: once で 2', pg_temp.b('once') || '{"interval":2}', 'interval'),
  ('interval: anytime で 2', pg_temp.b('anytime') || '{"interval":2}', 'interval'),
  ('interval: anytime で 99', pg_temp.b('anytime') || '{"interval":99}', 'interval'),
  ('interval: interval と weekdays が重なると interval', pg_temp.b('weekly') || '{"interval":0,"weekdays":[]}', 'interval'),
  -- weekdays
  ('weekdays: weekly でキーなし', pg_temp.b('weekly') - 'weekdays', 'weekdays'),
  ('weekdays: weekly で null', pg_temp.b('weekly') || '{"weekdays":null}', 'weekdays'),
  ('weekdays: 空', pg_temp.b('weekly') || '{"weekdays":[]}', 'weekdays'),
  ('weekdays: 0', pg_temp.b('weekly') || '{"weekdays":[0]}', 'weekdays'),
  ('weekdays: 8', pg_temp.b('weekly') || '{"weekdays":[8]}', 'weekdays'),
  ('weekdays: 範囲外が 1 つ混じる', pg_temp.b('weekly') || '{"weekdays":[1,3,8]}', 'weekdays'),
  ('weekdays: 重複', pg_temp.b('weekly') || '{"weekdays":[3,3]}', 'weekdays'),
  ('weekdays: 離れた重複', pg_temp.b('weekly') || '{"weekdays":[1,3,5,1]}', 'weekdays'),
  ('weekdays: 配列でない', pg_temp.b('weekly') || '{"weekdays":3}', 'weekdays'),
  ('weekdays: 文字列の配列', pg_temp.b('weekly') || '{"weekdays":["3"]}', 'weekdays'),
  ('weekdays: 小数', pg_temp.b('weekly') || '{"weekdays":[3.5]}', 'weekdays'),
  ('weekdays: daily で持つ', pg_temp.b('daily') || '{"weekdays":[1]}', 'weekdays'),
  ('weekdays: daily で空配列も持つ扱い', pg_temp.b('daily') || '{"weekdays":[]}', 'weekdays'),
  ('weekdays: monthly で持つ', pg_temp.b('monthly') || '{"weekdays":[1]}', 'weekdays'),
  ('weekdays: yearly で持つ', pg_temp.b('yearly') || '{"weekdays":[1]}', 'weekdays'),
  ('weekdays: once で持つ', pg_temp.b('once') || '{"weekdays":[1]}', 'weekdays'),
  ('weekdays: anytime で持つ', pg_temp.b('anytime') || '{"weekdays":[1]}', 'weekdays'),
  ('weekdays: weekdays と month_day が重なると weekdays', pg_temp.b('weekly') || '{"weekdays":[],"month_day":0}', 'weekdays'),
  -- month_day
  ('month_day: monthly で 0', pg_temp.b('monthly') || '{"month_day":0}', 'month_day'),
  ('month_day: monthly で 32', pg_temp.b('monthly') || '{"month_day":32}', 'month_day'),
  ('month_day: monthly で -1', pg_temp.b('monthly') || '{"month_day":-1}', 'month_day'),
  ('month_day: monthly で文字列', pg_temp.b('monthly') || '{"month_day":"2"}', 'month_day'),
  ('month_day: monthly で小数', pg_temp.b('monthly') || '{"month_day":2.5}', 'month_day'),
  ('month_day: yearly でキーなし', pg_temp.b('yearly') - 'month_day', 'month_day'),
  ('month_day: yearly で 0', pg_temp.b('yearly') || '{"month_day":0}', 'month_day'),
  ('month_day: yearly で 32', pg_temp.b('yearly') || '{"month_day":32}', 'month_day'),
  ('month_day: yearly 4 月 31 日', pg_temp.b('yearly') || '{"month":4,"month_day":31}', 'month_day'),
  ('month_day: yearly 6 月 31 日', pg_temp.b('yearly') || '{"month":6,"month_day":31}', 'month_day'),
  ('month_day: yearly 9 月 31 日', pg_temp.b('yearly') || '{"month":9,"month_day":31}', 'month_day'),
  ('month_day: yearly 11 月 31 日', pg_temp.b('yearly') || '{"month":11,"month_day":31}', 'month_day'),
  ('month_day: yearly 2 月 30 日', pg_temp.b('yearly') || '{"month":2,"month_day":30}', 'month_day'),
  ('month_day: yearly 2 月 31 日', pg_temp.b('yearly') || '{"month":2,"month_day":31}', 'month_day'),
  ('month_day: yearly で month も 0 のとき month_day が先', pg_temp.b('yearly') || '{"month":0,"month_day":0}', 'month_day'),
  ('month_day: daily で持つ', pg_temp.b('daily') || '{"month_day":1}', 'month_day'),
  ('month_day: weekly で持つ', pg_temp.b('weekly') || '{"month_day":1}', 'month_day'),
  ('month_day: once で持つ', pg_temp.b('once') || '{"month_day":1}', 'month_day'),
  ('month_day: anytime で持つ', pg_temp.b('anytime') || '{"month_day":1}', 'month_day'),
  ('month_day: month_day と week_of_month が重なると month_day', pg_temp.b('monthly') || '{"month_day":0,"week_of_month":9,"weekday":3}', 'month_day'),
  -- week_of_month
  ('week_of_month: 0', pg_temp.b('nth') || '{"week_of_month":0}', 'week_of_month'),
  ('week_of_month: 6', pg_temp.b('nth') || '{"week_of_month":6}', 'week_of_month'),
  ('week_of_month: -2', pg_temp.b('nth') || '{"week_of_month":-2}', 'week_of_month'),
  ('week_of_month: 文字列', pg_temp.b('nth') || '{"week_of_month":"1"}', 'week_of_month'),
  ('week_of_month: 小数', pg_temp.b('nth') || '{"week_of_month":1.5}', 'week_of_month'),
  ('week_of_month: weekly で持つ', pg_temp.b('weekly') || '{"week_of_month":1}', 'week_of_month'),
  ('week_of_month: daily で持つ', pg_temp.b('daily') || '{"week_of_month":1}', 'week_of_month'),
  ('week_of_month: yearly で持つ', pg_temp.b('yearly') || '{"week_of_month":1}', 'week_of_month'),
  ('week_of_month: yearly で持ち month が無いとき week_of_month が先', (pg_temp.b('yearly') - 'month') || '{"week_of_month":1}', 'week_of_month'),
  ('week_of_month: week_of_month と weekday が重なると week_of_month', pg_temp.b('nth') || '{"week_of_month":6,"weekday":9}', 'week_of_month'),
  -- weekday
  ('weekday: 0', pg_temp.b('nth') || '{"weekday":0}', 'weekday'),
  ('weekday: 8', pg_temp.b('nth') || '{"weekday":8}', 'weekday'),
  ('weekday: 文字列', pg_temp.b('nth') || '{"weekday":"3"}', 'weekday'),
  ('weekday: daily で持つ', pg_temp.b('daily') || '{"weekday":3}', 'weekday'),
  ('weekday: weekly で持つ', pg_temp.b('weekly') || '{"weekday":3}', 'weekday'),
  ('weekday: yearly で持つ', pg_temp.b('yearly') || '{"weekday":3}', 'weekday'),
  ('weekday: weekday と month が重なると weekday', pg_temp.b('daily') || '{"weekday":3,"month":3}', 'weekday'),
  -- month
  ('month: yearly でキーなし', pg_temp.b('yearly') - 'month', 'month'),
  ('month: yearly で null', pg_temp.b('yearly') || '{"month":null}', 'month'),
  ('month: yearly で 0', pg_temp.b('yearly') || '{"month":0}', 'month'),
  ('month: yearly で 13', pg_temp.b('yearly') || '{"month":13}', 'month'),
  ('month: yearly で文字列', pg_temp.b('yearly') || '{"month":"12"}', 'month'),
  ('month: yearly で 13 のとき month_day 31 は比べず month', pg_temp.b('yearly') || '{"month":13,"month_day":31}', 'month'),
  ('month: yearly で 0 のとき month_day 31 は比べず month', pg_temp.b('yearly') || '{"month":0,"month_day":31}', 'month'),
  ('month: yearly で month なしのとき month_day 31 は比べず month', (pg_temp.b('yearly') - 'month') || '{"month_day":31}', 'month'),
  ('month: daily で持つ', pg_temp.b('daily') || '{"month":1}', 'month'),
  ('month: weekly で持つ', pg_temp.b('weekly') || '{"month":1}', 'month'),
  ('month: monthly で持つ', pg_temp.b('monthly') || '{"month":1}', 'month'),
  ('month: once で持つ', pg_temp.b('once') || '{"month":1}', 'month'),
  ('month: anytime で持つ', pg_temp.b('anytime') || '{"month":1}', 'month'),
  ('month: month と start_date が重なると month', pg_temp.b('yearly') || '{"month":0,"start_date":"bad"}', 'month'),
  -- start_date
  ('start_date: キーなし', pg_temp.b('daily') - 'start_date', 'start_date'),
  ('start_date: null', pg_temp.b('daily') || '{"start_date":null}', 'start_date'),
  ('start_date: 1999-12-31', pg_temp.b('daily') || '{"start_date":"1999-12-31"}', 'start_date'),
  ('start_date: 2100-01-01', pg_temp.b('daily') || '{"start_date":"2100-01-01"}', 'start_date'),
  ('start_date: 存在しない日 2026-02-30', pg_temp.b('daily') || '{"start_date":"2026-02-30"}', 'start_date'),
  ('start_date: 平年の 2 月 29 日', pg_temp.b('daily') || '{"start_date":"2027-02-29"}', 'start_date'),
  ('start_date: 13 月', pg_temp.b('daily') || '{"start_date":"2026-13-01"}', 'start_date'),
  ('start_date: ゼロ埋めなし', pg_temp.b('daily') || '{"start_date":"2026-12-2"}', 'start_date'),
  ('start_date: 時刻つき', pg_temp.b('daily') || '{"start_date":"2026-12-02T00:00:00"}', 'start_date'),
  ('start_date: 前に空白', pg_temp.b('daily') || '{"start_date":" 2026-12-02"}', 'start_date'),
  ('start_date: スラッシュ', pg_temp.b('daily') || '{"start_date":"2026/12/02"}', 'start_date'),
  ('start_date: 年 0000', pg_temp.b('daily') || '{"start_date":"0000-01-01"}', 'start_date'),
  ('start_date: 数', pg_temp.b('daily') || '{"start_date":20261202}', 'start_date'),
  ('start_date: 空文字', pg_temp.b('daily') || '{"start_date":""}', 'start_date'),
  ('start_date: start_date と until が重なると start_date', pg_temp.b('daily') || '{"start_date":"2026-02-30","until":"2020-01-01"}', 'start_date'),
  -- until
  ('until: start_date より前', pg_temp.b('daily') || '{"until":"2026-12-01"}', 'until'),
  ('until: 2100-01-01', pg_temp.b('daily') || '{"until":"2100-01-01"}', 'until'),
  ('until: 形式違い', pg_temp.b('daily') || '{"until":"2026-12-5"}', 'until'),
  ('until: 存在しない日', pg_temp.b('daily') || '{"until":"2027-02-29"}', 'until'),
  ('until: 数', pg_temp.b('daily') || '{"until":20261231}', 'until'),
  ('until: once で持つ', pg_temp.b('once') || '{"until":"2026-12-31"}', 'until'),
  ('until: anytime で持つ', pg_temp.b('anytime') || '{"until":"2026-12-31"}', 'until'),
  ('until: once で until と count が重なると until', pg_temp.b('once') || '{"until":"2026-12-31","count":2}', 'until'),
  ('until: until が start_date より前で count も 0 のとき until が先', pg_temp.b('daily') || '{"until":"2026-12-01","count":0}', 'until'),
  ('until: until と count の両方で until が不正なら until', pg_temp.b('daily') || '{"until":"2026-12-01","count":3}', 'until'),
  -- count
  ('count: 0', pg_temp.b('daily') || '{"count":0}', 'count'),
  ('count: 1000', pg_temp.b('daily') || '{"count":1000}', 'count'),
  ('count: -1', pg_temp.b('daily') || '{"count":-1}', 'count'),
  ('count: 文字列', pg_temp.b('daily') || '{"count":"3"}', 'count'),
  ('count: 小数', pg_temp.b('daily') || '{"count":1.5}', 'count'),
  ('count: once で持つ', pg_temp.b('once') || '{"count":1}', 'count'),
  ('count: anytime で持つ', pg_temp.b('anytime') || '{"count":1}', 'count'),
  ('count: count が 0 で until もあるとき count が先', pg_temp.b('daily') || '{"until":"2026-12-31","count":0}', 'count'),
  -- combination
  ('combination: monthly で month_day と week_of_month・weekday の両方', pg_temp.b('nth') || '{"month_day":2}', 'combination'),
  ('combination: monthly でどちらも無い', pg_temp.b('monthly') - 'month_day', 'combination'),
  ('combination: monthly で week_of_month だけ', (pg_temp.b('monthly') - 'month_day') || '{"week_of_month":1}', 'combination'),
  ('combination: monthly で weekday だけ', (pg_temp.b('monthly') - 'month_day') || '{"weekday":3}', 'combination'),
  ('combination: monthly で month_day と week_of_month だけ', pg_temp.b('monthly') || '{"week_of_month":1}', 'combination'),
  ('combination: monthly で month_day と weekday だけ', pg_temp.b('monthly') || '{"weekday":3}', 'combination'),
  ('combination: until と count の両方', pg_temp.b('daily') || '{"until":"2026-12-31","count":3}', 'combination'),
  ('combination: weekly で until と count の両方', pg_temp.b('weekly') || '{"until":"2026-12-31","count":3}', 'combination'),
  ('combination: monthly の組み合わせと until・count が重なると monthly が先（どちらも combination）', pg_temp.b('monthly') || '{"week_of_month":1,"until":"2026-12-31","count":3}', 'combination');

select plan((select count(*)::integer from rule_cases) + 40);

select is(pg_temp.rule_result(rc.rule), rc.expected, rc.name) from rule_cases rc;

-- 整えた形: 10 キー全部入り、使わない項目は null、weekdays は昇順、日付は YYYY-MM-DD
select is(
  private.normalize_rule('{"freq":"daily","interval":3,"start_date":"2026-12-02"}'),
  '{"freq":"daily","interval":3,"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
  'normalize: daily keeps 10 keys, unused are null'
);
select is(
  (select count(*) from jsonb_object_keys(private.normalize_rule(pg_temp.b('daily')))),
  10::bigint, 'normalize: ten keys'
);
select is(
  private.normalize_rule('{"freq":"weekly","interval":2,"weekdays":[5,1,3],"start_date":"2026-12-02","count":4}')
    -> 'weekdays',
  '[1,3,5]'::jsonb, 'normalize: weekdays are stored in ascending order'
);
select is(
  private.normalize_rule('{"freq":"weekly","interval":2,"weekdays":[5,1,3],"start_date":"2026-12-02","count":4}'),
  '{"freq":"weekly","interval":2,"weekdays":[1,3,5],"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":4}'::jsonb,
  'normalize: weekly with count'
);
select is(
  private.normalize_rule('{"freq":"monthly","interval":1,"week_of_month":-1,"weekday":5,"start_date":"2026-12-02","until":"2027-12-31"}'),
  '{"freq":"monthly","interval":1,"weekdays":null,"month_day":null,"week_of_month":-1,"weekday":5,"month":null,"start_date":"2026-12-02","until":"2027-12-31","count":null}'::jsonb,
  'normalize: monthly last friday with until'
);
select is(
  private.normalize_rule('{"freq":"yearly","interval":1,"month":2,"month_day":29,"start_date":"2026-12-02"}'),
  '{"freq":"yearly","interval":1,"weekdays":null,"month_day":29,"week_of_month":null,"weekday":null,"month":2,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
  'normalize: yearly feb 29'
);
select is(
  private.normalize_rule('{"freq":"anytime","interval":1,"start_date":"2026-12-02","month_day":null}'),
  '{"freq":"anytime","interval":1,"weekdays":null,"month_day":null,"week_of_month":null,"weekday":null,"month":null,"start_date":"2026-12-02","until":null,"count":null}'::jsonb,
  'normalize: anytime'
);
select is(
  private.normalize_rule('{"freq":"once","interval":1,"start_date":"2026-12-02"}') ->> 'start_date',
  '2026-12-02', 'normalize: dates are YYYY-MM-DD strings'
);
select is(
  private.normalize_rule(private.normalize_rule(pg_temp.b('weekly') || '{"weekdays":[7,2]}')),
  private.normalize_rule(pg_temp.b('weekly') || '{"weekdays":[7,2]}'), 'normalize: idempotent'
);

-- 列: time_of_day の check（23514）。値の検査（SC022）は E-011-be-2
insert into public.families (id, name) values ('e0110000-0000-4000-8000-000000000001', 'E-011 rule family');

select throws_ok(
  format($f$ insert into public.routines (family_id, title, icon, frequency, sort_order, time_of_day)
             values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 1, %L) $f$, v),
  '23514', null, 'routines.time_of_day rejects ' || quote_literal(v)
)
from unnest(array['24:00', '12:60', '12:00:00', '1:00', '9:5', '', 'ab', ' 12:00', '12:00 ', '23:60', '99:99']) v;
select lives_ok(
  format($f$ insert into public.routines (family_id, title, icon, frequency, sort_order, time_of_day)
             values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 1, %L) $f$, v),
  'routines.time_of_day accepts ' || coalesce(v, 'null')
)
from unnest(array['00:00', '23:59', '12:30', null]) v;

-- 列: rule・freq・client_id
select col_not_null('public', 'routines', 'rule', 'routines.rule is not null');
select col_not_null('public', 'routines', 'freq', 'routines.freq is not null');
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, rule, sort_order)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', '{"freq":"hourly"}', 1) $$,
  '23514', null, 'routines.freq check rejects a rule with an unknown freq'
);
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, rule, sort_order)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', '{"interval":1}', 1) $$,
  '23502', null, 'routines.freq is required (rule without freq is rejected)'
);
select lives_ok(
  $$ insert into public.routines (id, family_id, title, icon, rule, sort_order)
     values ('e0110000-0000-4000-8000-0000000000a1', 'e0110000-0000-4000-8000-000000000001', 'x', 'drop',
             '{"freq":"weekly","interval":1,"weekdays":[3],"start_date":"2026-12-02"}', 1) $$,
  'a row inserted with a rule keeps it'
);
select is(
  (select freq from public.routines where id = 'e0110000-0000-4000-8000-0000000000a1'),
  'weekly', 'routines.freq follows rule'
);
select is(
  (select rule -> 'weekdays' from public.routines where id = 'e0110000-0000-4000-8000-0000000000a1'),
  '[3]'::jsonb, 'a row inserted with a rule is not overwritten by the legacy mapping'
);
update public.routines set rule = rule || '{"freq":"monthly"}'
where id = 'e0110000-0000-4000-8000-0000000000a1';
select is(
  (select freq from public.routines where id = 'e0110000-0000-4000-8000-0000000000a1'),
  'monthly', 'routines.freq is regenerated when rule changes'
);
select throws_ok(
  $$ update public.routines set freq = 'daily' where id = 'e0110000-0000-4000-8000-0000000000a1' $$,
  '428C9', null, 'routines.freq cannot be written directly'
);
select lives_ok(
  $$ insert into public.routines (family_id, title, icon, frequency, sort_order, client_id)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 1, 'e0110000-0000-4000-8000-0000000000c1') $$,
  'routines.client_id accepts a value'
);
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, frequency, sort_order, client_id)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 2, 'e0110000-0000-4000-8000-0000000000c1') $$,
  '23505', null, 'routines.client_id is unique'
);
select lives_ok(
  $$ insert into public.routines (family_id, title, icon, frequency, sort_order)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 3),
            ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'daily', 4) $$,
  'routines.client_id may be null on many rows'
);
-- 古い列と check は変えない（E-002 のテストが使う）
select throws_ok(
  $$ insert into public.routines (family_id, title, icon, frequency, sort_order)
     values ('e0110000-0000-4000-8000-000000000001', 'x', 'drop', 'hourly', 1) $$,
  '23514', null, 'legacy frequency check is kept'
);

-- private の関数は API の役割が実行できない
select is(
  (select count(*) from unnest(array[
     'private.rule_json(text,integer,integer[],integer,integer,integer,integer,date,date,integer)',
     'private.parse_rule_date(jsonb)', 'private.rule_has(jsonb,text)', 'private.rule_int(jsonb,text,integer,integer)',
     'private.days_in_month(integer,integer)', 'private.month_occurrence(integer,integer,integer,integer,integer)',
     'private.normalize_rule(jsonb)', 'private.is_scheduled(jsonb,date)',
     'private.legacy_rule(text,smallint[],smallint[],date)', 'private.routines_fill_rule()'
   ]) f, unnest(array['anon', 'authenticated']) r
   where has_function_privilege(r, f::regprocedure, 'execute')),
  0::bigint, 'private functions are not executable by anon or authenticated'
);
select is(
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'private' and p.proname in (
     'rule_json', 'parse_rule_date', 'rule_has', 'rule_int', 'days_in_month', 'month_occurrence',
     'normalize_rule', 'is_scheduled', 'legacy_rule', 'routines_fill_rule')
     and has_function_privilege('public', p.oid, 'execute')),
  0::bigint, 'private functions are not executable by public'
);
select is(
  (select provolatile::text from pg_proc where oid = 'private.is_scheduled(jsonb,date)'::regprocedure),
  'i', 'is_scheduled is immutable'
);

select * from finish();
rollback;
