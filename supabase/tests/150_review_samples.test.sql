-- B2-3 (B): 초록 사건의 표본 검토와 일괄 승인. 표본을 통과시켜야 일괄 승인할 수 있고, 표본 뒤에 바뀌거나 빨강이 된
-- 사건은 건너뛴다. ADR-019(제안), docs/REVIEW_CHECKLIST.md 2절. 인물과 자료는 모두 허구다.
begin;
select plan(27);

-- e1: editor, r1·r2: reviewer, u: 역할 없음(self 소유)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000015e01', 'e1@example.test'),
  ('00000000-0000-0000-0000-000000015f01', 'r1@example.test'),
  ('00000000-0000-0000-0000-000000015f02', 'r2@example.test'),
  ('00000000-0000-0000-0000-000000015b01', 'u@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000015e01', 'editor'),
  ('00000000-0000-0000-0000-000000015f01', 'reviewer'),
  ('00000000-0000-0000-0000-000000015f02', 'reviewer');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000015b01', 'self', '00000000-0000-0000-0000-000000015b01', '1990-01-01', 'day');

create function pg_temp.login(p_uid text) returns void language sql as $f$
  select set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_uid), true);
$f$;
grant execute on function pg_temp.login(text) to authenticated;

-- ---- 작업본 준비 (e1) -------------------------------------------------------------
-- D: 초록 16개 + 빨강 1개(선택의 이유) + 근거 없는 1개. D2: 초록 2개. L: 살아 있는 인물(초록 없음).
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000015e01');
select set_config('t.d', public.create_public_person('허구 인물 가', 'fictional-a-15', '1879-01-01', 'year', '1955-01-01', 'year')::text, true);
select set_config('t.d2', public.create_public_person('허구 인물 나', 'fictional-b-15', '1801-01-01', 'year', '1870-01-01', 'year')::text, true);
select set_config('t.l', public.create_public_person('허구 인물 다', 'fictional-c-15', '1990-01-01', 'year')::text, true);
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
select current_setting('t.d')::uuid, 'past', 'failure', 'date', make_date(1900 + i, 1, 1), 'year', '허구 사건 ' || i
from generate_series(1, 16) i;
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title) values
  (current_setting('t.d')::uuid, 'past', 'choice', 'date', '1930-01-01', 'year', '허구의 선택'),
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1931-01-01', 'year', '근거 없는 허구 사건'),
  (current_setting('t.d2')::uuid, 'past', 'failure', 'date', '1820-01-01', 'year', '허구 나 사건 1'),
  (current_setting('t.d2')::uuid, 'past', 'failure', 'date', '1830-01-01', 'year', '허구 나 사건 2'),
  (current_setting('t.l')::uuid, 'past', 'failure', 'date', '2015-01-01', 'year', '허구 다 사건');
insert into public.event_choices (event_id, options, rationale)
select id, '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유'
from public.life_events where title = '허구의 선택';

reset role;
insert into public.source_documents (id, source_type, title, license)
values ('30000000-0000-0000-0000-000000015001', 'official_record', '허구 연보', 'fictional');
insert into public.claims (event_id, field, source_document_id, excerpt, locator, status)
select e.id, f, '30000000-0000-0000-0000-000000015001', '허구 근거', '1쪽', 'verified'
from public.life_events e cross join unnest(array['time', 'choice.rationale']) f
where e.person_id in (current_setting('t.d')::uuid, current_setting('t.d2')::uuid, current_setting('t.l')::uuid)
  and e.title <> '근거 없는 허구 사건'
  and (f = 'time' or e.event_type = 'choice');

-- ---- 권한 -----------------------------------------------------------------------
select ok(not has_function_privilege('ingestion_writer', 'public.review_sample_start(uuid)', 'execute'),
          '수집 워커는 표본을 뽑을 수 없다');
select ok(not has_function_privilege('ingestion_writer', 'public.review_approve_green(uuid)', 'execute'),
          '수집 워커는 일괄 승인할 수 없다');
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000015e01');
select throws_ok($$ select * from public.review_sample_start(current_setting('t.d')::uuid) $$, '42501', null,
                 'editor는 표본을 뽑을 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000015f01');
select throws_ok($$ select * from public.review_sample_start('10000000-0000-0000-0000-000000015b01') $$, 'P0002', null,
                 'self는 없음으로 답한다');
select throws_ok($$ select * from public.review_sample_start(current_setting('t.l')::uuid) $$, '55000', null,
                 '초록 사건이 없으면 표본을 뽑을 수 없다 (살아 있는 인물)');
select throws_ok($$ select * from public.review_samples $$, '42501', null, '표본 테이블은 직접 읽을 수 없다');

-- ---- 표본 뽑기 ---------------------------------------------------------------------
create temp table s1 on commit drop as select * from public.review_sample_start(current_setting('t.d')::uuid);
select set_config('t.s1', (select distinct sample_id::text from s1), true);
select is((select count(distinct event_id)::int from s1), 4, '초록 16개면 20%(올림)인 4개를 뽑는다');
select is((select count(*)::int from s1 where excerpt = '허구 근거' and source_title = '허구 연보' and locator = '1쪽'),
          (select count(*)::int from s1), '표본 사건의 채택된 근거와 출처를 돌려준다');
reset role;
select is((select cardinality(event_ids) from public.review_samples where id = current_setting('t.s1')::uuid), 16,
          '대상은 초록이고 근거가 갖춰진 사건만 (빨강·근거 없음 제외)');
select ok(not exists (select 1 from public.review_samples s, public.life_events e
                      where s.id = current_setting('t.s1')::uuid and e.id = any (s.event_ids)
                        and e.title in ('허구의 선택', '근거 없는 허구 사건')),
          '빨강과 근거 없는 사건은 대상이 아니다');
set local role authenticated;
select is((select count(distinct event_id)::int from public.review_sample_start(current_setting('t.d2')::uuid)), 2,
          '대상이 3개보다 적으면 전부 뽑는다');

-- ---- 표본 결과 기록 ------------------------------------------------------------------
select throws_ok($$ select * from public.review_approve_green(current_setting('t.s1')::uuid) $$, '55000', null,
                 '결과를 기록하기 전에는 일괄 승인할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000015f02');
select throws_ok($$ select public.review_sample_finish(current_setting('t.s1')::uuid, true) $$, 'P0002', null,
                 '다른 reviewer는 남의 표본 결과를 기록할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000015f01');
select throws_ok($$ select public.review_sample_finish(current_setting('t.s1')::uuid, false) $$, '22023', null,
                 '실패에는 사유가 필요하다');
select lives_ok($$ select public.review_sample_finish(current_setting('t.s1')::uuid, true) $$, '표본 통과를 기록한다');
select throws_ok($$ select public.review_sample_finish(current_setting('t.s1')::uuid, false, '다시') $$, '55000', null,
                 '이미 기록한 표본');
select pg_temp.login('00000000-0000-0000-0000-000000015f02');
select throws_ok($$ select * from public.review_approve_green(current_setting('t.s1')::uuid) $$, 'P0002', null,
                 '다른 reviewer는 남의 표본으로 승인할 수 없다');

-- ---- 표본 뒤 변경: 바뀐 사건과 빨강이 된 사건은 건너뛴다 --------------------------------------
reset role;
update public.life_events set summary = '표본 뒤에 고친 요약' where title = '허구 사건 1';
insert into public.review_flags (event_id, kind, message)
select id, 'other', '표본 뒤에 생긴 표시' from public.life_events where title = '허구 사건 2';
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000015f01');
select is((select approved || ':' || skipped from public.review_approve_green(current_setting('t.s1')::uuid)), '14:2',
          '바뀐 사건 1개와 빨강이 된 사건 1개를 건너뛰고 나머지를 승인한다');
reset role;
select is((select count(*)::int from public.life_events
           where person_id = current_setting('t.d')::uuid and draft_status = 'verified' and published_version_id is not null),
          14, '승인한 사건은 공개 버전이 생긴다');
select is((select string_agg(draft_status, ',' order by title) from public.life_events
           where title in ('허구 사건 1', '허구 사건 2')), 'in_review,in_review', '건너뛴 사건은 검토 대기로 남는다');
select is((select (detail ->> 'approved') || ':' || (detail ->> 'skipped') || ':' || actor_profile_id::text
           from public.audit_log where action = 'review_approve_batch'),
          '14:2:00000000-0000-0000-0000-000000015f01', '일괄 승인은 감사 기록에 남는다');
select is((select count(*)::int from public.audit_log where action = 'review_approve'
           and target_id in (select id from public.life_events where person_id = current_setting('t.d')::uuid)),
          14, '사건마다 승인 감사 기록도 남는다');
set local role authenticated;
select throws_ok($$ select * from public.review_approve_green(current_setting('t.s1')::uuid) $$, '55000', null,
                 '표본은 한 번만 쓴다');

-- ---- 실패한 표본, 만료된 표본 -----------------------------------------------------------
select set_config('t.s2', (select distinct sample_id::text from public.review_sample_start(current_setting('t.d2')::uuid)), true);
select lives_ok($$ select public.review_sample_finish(current_setting('t.s2')::uuid, false, '인용이 원문과 다름') $$,
                '실패를 사유와 함께 기록한다');
select throws_ok($$ select * from public.review_approve_green(current_setting('t.s2')::uuid) $$, '55000', null,
                 '실패한 표본으로는 일괄 승인할 수 없다');
select set_config('t.s3', (select distinct sample_id::text from public.review_sample_start(current_setting('t.d2')::uuid)), true);
select public.review_sample_finish(current_setting('t.s3')::uuid, true);
reset role;
update public.review_samples set created_at = now() - interval '25 hours' where id = current_setting('t.s3')::uuid;
set local role authenticated;
select throws_ok($$ select * from public.review_approve_green(current_setting('t.s3')::uuid) $$, '55000', null,
                 '24시간이 지난 표본으로는 승인할 수 없다');
reset role;
select is((select count(*)::int from public.life_events where person_id = current_setting('t.d2')::uuid and draft_status = 'verified'),
          0, '실패·만료 표본으로는 아무것도 승인되지 않는다');

select * from finish();
rollback;
