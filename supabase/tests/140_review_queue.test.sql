-- B2-3 (B): 위험도(빨강/초록), 검토 대기열, 검토 항목, AI 도우미 표시. ADR-019(제안), docs/REVIEW_CHECKLIST.md.
-- 인물과 자료는 모두 허구다.
begin;
select plan(43);

-- e1: editor, r1: reviewer, u: 역할 없음(self 소유)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000014e01', 'e1@example.test'),
  ('00000000-0000-0000-0000-000000014f01', 'r1@example.test'),
  ('00000000-0000-0000-0000-000000014b01', 'u@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000014e01', 'editor'),
  ('00000000-0000-0000-0000-000000014f01', 'reviewer');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000014b01', 'self', '00000000-0000-0000-0000-000000014b01', '1990-01-01', 'day');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title)
values ('20000000-0000-0000-0000-000000014b01', '10000000-0000-0000-0000-000000014b01', 'past', 'memory', 'age', 20, '나의 기억');

grant ingestion_writer to postgres with set true;
create function pg_temp.as_ingestion(p_sql text) returns void language plpgsql as $f$
begin
  set local role ingestion_writer;
  execute p_sql;
  reset role;
end;
$f$;
create function pg_temp.login(p_uid text) returns void language sql as $f$
  select set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_uid), true);
$f$;
-- 대기열의 한 행 (reviewer로 호출)
create function pg_temp.q(p_id text)
returns table (risk text, risk_reasons text[], claims_proposed int, claims_verified int,
               missing_evidence text[], open_flags int, can_approve boolean)
language sql as $f$
  select q.risk, q.risk_reasons, q.claims_proposed, q.claims_verified, q.missing_evidence, q.open_flags, q.can_approve
  from public.review_queue(null, 200) q where q.target_id = p_id::uuid;
$f$;
grant execute on function pg_temp.login(text), pg_temp.q(text) to authenticated;

-- ---- 작업본 준비 (e1) -------------------------------------------------------------
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000014e01');
select set_config('t.d', public.create_public_person('허구 사망 인물', 'fictional-dead-14', '1879-01-01', 'year', '1955-01-01', 'year')::text, true);
select set_config('t.l', public.create_public_person('허구 생존 인물', 'fictional-living-14', '1990-01-01', 'year')::text, true);
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title) values
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1910-01-01', 'year', '허구의 실패'),
  (current_setting('t.d')::uuid, 'past', 'choice', 'date', '1914-01-01', 'year', '허구의 선택'),
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1916-01-01', 'year', '허구의 민감 사건'),
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1930-01-01', 'year', '뒤늦게 시작한 허구의 일'),
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1940-01-01', 'year', '근거 없는 허구 사건'),
  (current_setting('t.l')::uuid, 'past', 'failure', 'date', '2015-01-01', 'year', '허구의 생존 사건');
select set_config('t.g1', (select id::text from public.life_events where title = '허구의 실패'), true);
select set_config('t.g2', (select id::text from public.life_events where title = '허구의 선택'), true);
select set_config('t.g3', (select id::text from public.life_events where title = '허구의 민감 사건'), true);
select set_config('t.g4', (select id::text from public.life_events where title = '뒤늦게 시작한 허구의 일'), true);
select set_config('t.g5', (select id::text from public.life_events where title = '근거 없는 허구 사건'), true);
select set_config('t.l1', (select id::text from public.life_events where title = '허구의 생존 사건'), true);
insert into public.event_choices (event_id, options, rationale)
values (current_setting('t.g2')::uuid, '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유');

-- 채택된 근거와 민감 표시는 fixture로 바로 넣는다 (g5에는 근거를 넣지 않는다)
reset role;
update public.life_events set sensitive = true where id = current_setting('t.g3')::uuid;
insert into public.source_documents (id, source_type, title, license)
values ('30000000-0000-0000-0000-000000014001', 'official_record', '허구 연보', 'fictional');
insert into public.claims (person_id, field, source_document_id, excerpt, locator, status)
select p.id, f, '30000000-0000-0000-0000-000000014001', '허구 근거', '1쪽', 'verified'
from public.people p cross join unnest(array['birth', 'death']) f
where p.id in (current_setting('t.d')::uuid, current_setting('t.l')::uuid)
  and ((f = 'birth' and p.birth_on is not null) or (f = 'death' and p.death_on is not null));
insert into public.claims (event_id, field, source_document_id, excerpt, locator, status)
select e.id, f, '30000000-0000-0000-0000-000000014001', '허구 근거', '2쪽', 'verified'
from public.life_events e cross join unnest(array['time', 'choice.rationale']) f
where e.person_id in (current_setting('t.d')::uuid, current_setting('t.l')::uuid)
  and e.id <> current_setting('t.g5')::uuid
  and (f = 'time' or e.event_type = 'choice');
insert into public.claims (event_id, field, source_document_id, excerpt, status)
values (current_setting('t.g1')::uuid, 'summary', '30000000-0000-0000-0000-000000014001', '허구 요약 근거', 'proposed');
insert into public.extraction_runs (id, source_document_id, model, prompt_version, status, started_at, finished_at)
values ('40000000-0000-0000-0000-000000014001', '30000000-0000-0000-0000-000000014001', 'fictional-model', 'v0',
        'succeeded', now(), now());

-- ---- 권한 -----------------------------------------------------------------------
select ok(not has_function_privilege('ingestion_writer', 'public.review_queue(text, int)', 'execute'),
          '수집 워커는 대기열을 볼 수 없다');
select ok(not has_function_privilege('ingestion_writer', 'public.resolve_review_flag(uuid, text)', 'execute'),
          '수집 워커는 표시를 처리할 수 없다');
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000014e01');
select throws_ok($$ select * from public.review_queue() $$, '42501', null, 'editor는 대기열을 볼 수 없다');
select throws_ok($$ select public.review_item('event', current_setting('t.g1')::uuid) $$, '42501', null,
                 'editor는 검토 항목을 볼 수 없다');

select pg_temp.login('00000000-0000-0000-0000-000000014f01');
select throws_ok($$ select * from public.review_queue('blue') $$, '22023', null, '위험도는 red·green만');
select throws_ok($$ select * from public.review_queue(null, 0) $$, '22023', null, '개수는 1-200');

-- ---- 위험도 ------------------------------------------------------------------------
select is((select risk || ':' || cardinality(risk_reasons) from pg_temp.q(current_setting('t.g1'))), 'green:0',
          '사망한 인물의 사실 위주 사건은 초록');
select is((select risk_reasons from pg_temp.q(current_setting('t.g2'))), array['interpretation'],
          '선택의 이유가 있으면 빨강 (해석)');
select is((select risk_reasons from pg_temp.q(current_setting('t.g3'))), array['sensitive'], '민감 사건은 빨강');
select is((select risk_reasons from pg_temp.q(current_setting('t.g4'))), array['evaluative_wording'],
          '평가 표현이 있으면 빨강');
select is((select risk_reasons from pg_temp.q(current_setting('t.l1'))), array['living'], '살아 있는 인물의 사건은 빨강');
select is((select risk from pg_temp.q(current_setting('t.d'))), 'green', '사망한 인물은 초록');
select is((select risk_reasons from pg_temp.q(current_setting('t.l'))), array['living'], '살아 있는 인물은 빨강');

-- ---- 대기열 내용과 정렬 --------------------------------------------------------------
select is((select array_agg(risk) from public.review_queue()),
          (select array_agg(risk order by risk = 'red') from public.review_queue()),
          '초록이 빨강보다 먼저 나온다');
select is((select count(*)::int from public.review_queue('green') where risk = 'red'), 0, 'green만 고르면 빨강이 없다');
select is((select count(*)::int from public.review_queue('red') where risk = 'green'), 0, 'red만 고르면 초록이 없다');
select is((select count(*)::int from public.review_queue(null, 2)), 2, '개수 제한');
select ok(not exists (select 1 from public.review_queue(null, 200) where person_id = '10000000-0000-0000-0000-000000014b01'),
          'self 기록은 대기열에 없다');
select is((select claims_proposed || ':' || claims_verified from pg_temp.q(current_setting('t.g1'))), '1:1',
          '근거 수 (제안·채택)');
select is((select missing_evidence from pg_temp.q(current_setting('t.g5'))), array['time'], '빠진 근거를 보여준다');
select is((select can_approve from pg_temp.q(current_setting('t.g5'))), false, '근거가 빠지면 승인할 수 없음으로 표시');
select is((select can_approve from pg_temp.q(current_setting('t.g1'))), true, '승인할 수 있는 항목');

-- ---- AI 도우미 표시 (워커) ------------------------------------------------------------
reset role;
select lives_ok(format($q$ select pg_temp.as_ingestion($s$insert into public.review_flags (event_id, kind, message, extraction_run_id)
     values ('%s', 'quote_not_found', '인용을 원문에서 찾지 못함', '40000000-0000-0000-0000-000000014001')$s$) $q$,
     current_setting('t.g1')), '워커는 도우미 표시를 넣을 수 있다');
select is((select produced_by || ':' || coalesce(resolution, '-') from public.review_flags where event_id = current_setting('t.g1')::uuid),
          'ai:-', '워커가 넣은 표시는 ai, 처리 전');
select throws_ok(format($q$ select pg_temp.as_ingestion($s$insert into public.review_flags (event_id, kind, message, produced_by, extraction_run_id)
     values ('%s', 'other', 'x', 'rule', '40000000-0000-0000-0000-000000014001')$s$) $q$, current_setting('t.g1')),
     '42501', null, '워커는 produced_by를 정할 수 없다');
select throws_ok(format($q$ select pg_temp.as_ingestion($s$insert into public.review_flags (event_id, kind, message)
     values ('%s', 'other', 'x')$s$) $q$, current_setting('t.g1')),
     '23514', null, 'AI 표시에는 추출 실행 기록이 필요하다');
select throws_ok($q$ select pg_temp.as_ingestion($s$insert into public.review_flags (event_id, kind, message, extraction_run_id)
     values ('20000000-0000-0000-0000-000000014b01', 'other', 'x', '40000000-0000-0000-0000-000000014001')$s$) $q$,
     '42501', null, 'self 사건에는 표시를 넣을 수 없다');
select throws_ok($q$ select pg_temp.as_ingestion($s$select * from public.review_flags$s$) $q$,
     '42501', null, '워커는 표시를 읽을 수 없다');

set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000014f01');
select is((select risk || ':' || array_to_string(risk_reasons, ',') || ':' || open_flags from pg_temp.q(current_setting('t.g1'))),
          'red:open_flags:1', '처리 안 된 표시가 있으면 빨강');

-- ---- 검토 항목 ---------------------------------------------------------------------
select is((select array_agg(k order by k) from jsonb_object_keys(public.review_item('event', current_setting('t.g1')::uuid)) k),
          array['can_approve', 'choice', 'claims', 'draft', 'evaluative_wording', 'flags', 'id', 'missing_evidence',
                'person', 'published', 'risk', 'risk_reasons', 'target', 'terms'],
          '사건 항목의 키는 고정');
select is((select array_agg(k order by k) from jsonb_object_keys(public.review_item('person', current_setting('t.d')::uuid)) k),
          array['can_approve', 'claims', 'flags', 'id', 'missing_evidence', 'person', 'published', 'risk',
                'risk_reasons', 'target', 'terms'],
          '인물 항목의 키는 고정');
select is((select jsonb_array_length(j -> 'claims') || ':' || jsonb_array_length(j -> 'flags') || ':' || (j -> 'claims' -> 0 -> 'source' ->> 'title')
           from (select public.review_item('event', current_setting('t.g1')::uuid) j) s),
          '2:1:허구 연보', '사건 항목에 근거·출처·표시가 들어 있다');
select is((select public.review_item('event', current_setting('t.g4')::uuid) -> 'evaluative_wording'), '["뒤늦게"]'::jsonb,
          '찾은 평가 표현을 보여준다');
select ok(public.review_item('event', current_setting('t.g1')::uuid)::text !~ '000000014e01',
          '검토 항목에 작성자 id를 내보내지 않는다');
select throws_ok($$ select public.review_item('event', '20000000-0000-0000-0000-000000014b01') $$, 'P0002', null,
                 'self 사건은 없음으로 답한다');

-- ---- 표시 처리 ---------------------------------------------------------------------
select set_config('t.f', (select f ->> 'id' from jsonb_array_elements(public.review_item('event', current_setting('t.g1')::uuid) -> 'flags') f), true);
select pg_temp.login('00000000-0000-0000-0000-000000014e01');
select throws_ok($$ select public.resolve_review_flag(current_setting('t.f')::uuid, 'dismissed') $$, '42501', null,
                 'editor는 표시를 처리할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000014f01');
select throws_ok($$ select public.resolve_review_flag(current_setting('t.f')::uuid, 'ignore') $$, '22023', null,
                 '처리는 fixed·dismissed만');
select lives_ok($$ select public.resolve_review_flag(current_setting('t.f')::uuid, 'dismissed') $$, 'reviewer는 표시를 처리한다');
select is((select risk from pg_temp.q(current_setting('t.g1'))), 'green', '처리한 표시는 위험도에서 빠진다');
select throws_ok($$ select public.resolve_review_flag(current_setting('t.f')::uuid, 'fixed') $$, '55000', null,
                 '이미 처리한 표시');
reset role;
select is((select actor_profile_id::text || ':' || (detail ->> 'resolution') from public.audit_log where action = 'resolve_review_flag'),
          '00000000-0000-0000-0000-000000014f01:dismissed', '표시 처리는 감사 기록에 남는다');

-- ---- 평가 표현 규칙 --------------------------------------------------------------------
select is(private.evaluative_hits('이미 70세에 늦은나이로 고작 시작'), array['고작', '늦은 나이', '이미 …세에'],
          '평가 표현을 찾는다');
select is(private.evaluative_hits('이미 끝난 허구의 일'), array[]::text[], '평가 표현이 없으면 빈 목록');

select * from finish();
rollback;
