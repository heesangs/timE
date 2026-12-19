-- 수집 워커 DB 역할(ingestion_writer): 인물 작업본을 ai_extracted로만 넣을 수 있고, 공개·검토 상태를 정하거나
-- 사용자 데이터를 읽을 수 없다. docs/DATABASE.md 4.5·6.2·7.2·7.6절, AGENTS.md 9절.
begin;
select plan(30);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'owner@example.test');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-0000000000c1', 'self', '00000000-0000-0000-0000-0000000000c1', '1990-01-01', 'day');

-- 테스트 안에서만 postgres가 ingestion_writer로 바꿀 수 있게 한다 (rollback으로 되돌린다).
grant ingestion_writer to postgres with set true;

-- 문장 하나만 ingestion_writer로 실행한다. pgTAP 함수는 postgres로 돈다.
-- 오류가 나면 throws_ok의 하위 트랜잭션이 되돌려지면서 role 설정도 함께 되돌아간다.
create function pg_temp.as_ingestion(p_sql text) returns void language plpgsql as $f$
begin
  set local role ingestion_writer;
  execute p_sql;
  reset role;
end;
$f$;

select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (id, kind, display_name, birth_on, birth_precision)
     values ('10000000-0000-0000-0000-0000000000c2', 'public_figure', '허구 인물', '1879-01-01', 'year')$s$) $q$,
  '공개 인물 작업본을 넣을 수 있다');
select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('20000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c2',
             'past', 'choice', 'date', '1900-01-01', 'year', '허구의 선택')$s$) $q$,
  '공개 인물 사건 작업본을 넣을 수 있다');

select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind, display_name, draft_status) values ('public_figure', 'x', 'verified')$s$) $q$,
  '42501', null, 'draft_status를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind, display_name, visibility) values ('public_figure', 'x', 'public')$s$) $q$,
  '42501', null, 'visibility를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_age, title, published_version_id)
     values ('10000000-0000-0000-0000-0000000000c2', 'past', 'choice', 'age', 20, 'x', null)$s$) $q$,
  '42501', null, 'published_version_id를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.people (kind) values ('self')$s$) $q$,
  '42501', null, 'self Person을 만들 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-0000000000c1', 'past', 'memory', 'age', 20, 'x')$s$) $q$,
  '42501', null, '사용자의 self Person에 사건을 넣을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.people$s$) $q$, '42501', null, 'people을 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.profiles$s$) $q$, '42501', null, 'profiles를 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select action from public.audit_log$s$) $q$, '42501', null, 'audit_log를 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$update public.life_events set title = 'x' where id = '20000000-0000-0000-0000-0000000000c1'$s$) $q$,
  '42501', null, '고칠 수 없다 (insert만)');


select is((select draft_status || ':' || coalesce(published_version_id::text, 'null') from public.people
           where id = '10000000-0000-0000-0000-0000000000c2'),
          'ai_extracted:null', '넣은 Person은 ai_extracted, 공개 버전 없음');
select is((select draft_status || ':' || coalesce(author_profile_id::text, 'null') || ':' || age_min
           from public.life_events where id = '20000000-0000-0000-0000-0000000000c1'),
          'ai_extracted:null:20.00', '넣은 사건은 ai_extracted, 작성자 없음, 나이 계산됨');
-- ---- B2-1: 출처·실행 기록·근거·선택·분류어 -----------------------------------
-- self 사건 하나와 허구 어휘 하나(postgres로 준비)
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title)
values ('20000000-0000-0000-0000-0000000000c9', '10000000-0000-0000-0000-0000000000c1', 'past', 'choice', 'age', 20, '나의 선택');
insert into public.taxonomy_terms (taxonomy_version, facet, slug, label) values (1, 'value', 'fictional-freedom', '허구 자유');
insert into public.taxonomy_terms (taxonomy_version, facet, slug, label, status) values (1, 'value', 'fictional-old', '허구 옛말', 'deprecated');
select set_config('t.term', (select id::text from public.taxonomy_terms where slug = 'fictional-freedom'), true);

select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.source_documents (id, source_type, title, license, content_hash)
     values ('30000000-0000-0000-0000-0000000000c1', 'biography', '허구 평전', 'fictional', 'hash-c1')$s$) $q$,
  '출처를 넣을 수 있다 (기본 reference_only)');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.source_documents (source_type, title, license, retention)
     values ('biography', 'x', 'fictional', 'licensed_full')$s$) $q$,
  '42501', null, 'licensed_full 출처는 넣을 수 없다 (사람이 확인)');
select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.extraction_runs (id, source_document_id, model, prompt_version, status, started_at, finished_at)
     values ('40000000-0000-0000-0000-0000000000c1', '30000000-0000-0000-0000-0000000000c1', 'fictional-model', 'p1', 'succeeded', now(), now())$s$) $q$,
  '추출 실행 기록을 넣을 수 있다');
select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (id, event_id, field, source_document_id, excerpt, extraction_run_id, confidence)
     values ('50000000-0000-0000-0000-0000000000c1', '20000000-0000-0000-0000-0000000000c1', 'time',
             '30000000-0000-0000-0000-0000000000c1', '1900년에 길을 골랐다.', '40000000-0000-0000-0000-0000000000c1', 0.9)$s$) $q$,
  '사건 근거를 넣을 수 있다');
select is((select extracted_by || ':' || status from public.claims where id = '50000000-0000-0000-0000-0000000000c1'),
          'ai:proposed', '워커가 넣은 근거는 ai·proposed');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (event_id, field, source_document_id, excerpt, extraction_run_id, status)
     values ('20000000-0000-0000-0000-0000000000c1', 'time', '30000000-0000-0000-0000-0000000000c1', 'x',
             '40000000-0000-0000-0000-0000000000c1', 'verified')$s$) $q$,
  '42501', null, '근거 상태를 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (event_id, field, source_document_id, excerpt, extraction_run_id, extracted_by)
     values ('20000000-0000-0000-0000-0000000000c1', 'time', '30000000-0000-0000-0000-0000000000c1', 'x',
             '40000000-0000-0000-0000-0000000000c1', 'human')$s$) $q$,
  '42501', null, '추출 방식을 지정할 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (event_id, field, source_document_id, excerpt)
     values ('20000000-0000-0000-0000-0000000000c1', 'time', '30000000-0000-0000-0000-0000000000c1', 'x')$s$) $q$,
  '23514', null, 'AI 근거에는 추출 실행 기록이 있어야 한다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (event_id, field, source_document_id, excerpt, extraction_run_id)
     values ('20000000-0000-0000-0000-0000000000c9', 'time', '30000000-0000-0000-0000-0000000000c1', 'x',
             '40000000-0000-0000-0000-0000000000c1')$s$) $q$,
  '42501', null, 'self 사건에는 근거를 넣을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.claims (person_id, field, source_document_id, excerpt, extraction_run_id)
     values ('10000000-0000-0000-0000-0000000000c1', 'birth', '30000000-0000-0000-0000-0000000000c1', 'x',
             '40000000-0000-0000-0000-0000000000c1')$s$) $q$,
  '42501', null, 'self Person에는 근거를 넣을 수 없다');

select lives_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.event_choices (event_id, options, rationale)
     values ('20000000-0000-0000-0000-0000000000c1', '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유')$s$) $q$,
  '선택을 넣을 수 있다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$insert into public.event_choices (event_id, options)
     values ('20000000-0000-0000-0000-0000000000c9', '[{"label": "x", "chosen": true}]')$s$) $q$,
  '42501', null, 'self 사건에는 선택을 넣을 수 없다');
select lives_ok(
  format($q$ select pg_temp.as_ingestion($s$insert into public.event_terms (event_id, term_id, weight, claim_id)
     values ('20000000-0000-0000-0000-0000000000c1', %s, 1, '50000000-0000-0000-0000-0000000000c1')$s$) $q$,
     current_setting('t.term')),
  '사건 분류어를 넣을 수 있다 (근거 claim 포함)');
create function pg_temp.ingestion_term_slugs() returns text[] language plpgsql as $f$
declare r text[];
begin
  set local role ingestion_writer;
  select array_agg(slug::text order by slug) into r from public.taxonomy_terms
  where slug like 'fictional-%'; -- v1 시드는 뺀다
  reset role;
  return r;
end;
$f$;
select is(pg_temp.ingestion_term_slugs(), array['fictional-freedom'], '어휘는 쓰는 중(active)인 것만 읽는다');
select is((select draft_status from public.life_events where id = '20000000-0000-0000-0000-0000000000c1'),
          'ai_extracted', '선택·분류어를 넣어도 AI 작업본은 ai_extracted로 남는다');

select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.claims$s$) $q$, '42501', null, 'claims를 읽을 수 없다');
select throws_ok(
  $q$ select pg_temp.as_ingestion($s$select id from public.source_documents$s$) $q$, '42501', null, 'source_documents를 읽을 수 없다');

select * from finish();
rollback;
