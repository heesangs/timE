-- 출처·근거·추출 기록·분류어 원본 테이블: 클라이언트는 역할과 관계없이 직접 읽거나 쓸 수 없다.
-- 근거는 만든 뒤 내용을 바꿀 수 없다. docs/DATABASE.md 4.4·7.2·7.6절. 인물과 자료는 모두 허구다.
begin;
select plan(38);

-- u: 역할 없음, e: editor, r: reviewer, a: admin
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000010b01', 'u@example.test'),
  ('00000000-0000-0000-0000-000000010e01', 'e@example.test'),
  ('00000000-0000-0000-0000-000000010f01', 'r@example.test'),
  ('00000000-0000-0000-0000-000000010c01', 'a@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000010e01', 'editor'),
  ('00000000-0000-0000-0000-000000010f01', 'reviewer'),
  ('00000000-0000-0000-0000-000000010c01', 'admin');

insert into public.people (id, kind, display_name, birth_on, birth_precision, death_on, death_precision)
values ('10000000-0000-0000-0000-000000010001', 'public_figure', '허구 인물', '1879-01-01', 'year', '1955-01-01', 'year');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
values ('20000000-0000-0000-0000-000000010001', '10000000-0000-0000-0000-000000010001',
        'past', 'choice', 'date', '1914-01-01', 'year', '허구의 선택');
insert into public.source_documents (id, source_type, title, license)
values ('30000000-0000-0000-0000-000000010001', 'biography', '허구 평전', 'fictional');
insert into public.claims (id, event_id, field, source_document_id, locator, excerpt)
values ('50000000-0000-0000-0000-000000010001', '20000000-0000-0000-0000-000000010001', 'time',
        '30000000-0000-0000-0000-000000010001', '12쪽', '1914년에 회사를 그만두었다.');

-- ---- 클라이언트 직접 접근 불가 -------------------------------------------------------
-- anon
set local role anon;
select throws_ok(format('select 1 from public.%I', t), '42501', null, format('anon은 %s를 읽을 수 없다', t))
from unnest(array['source_documents', 'extraction_runs', 'claims', 'taxonomy_terms', 'event_terms',
                  'person_terms', 'event_choices']) t;
reset role;

-- 로그인한 사용자: 역할이 없어도, editor·reviewer·admin이어도 같다
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000010b01", "role": "authenticated"}', true);
select throws_ok(format('select 1 from public.%I', t), '42501', null, format('일반 사용자는 %s를 읽을 수 없다', t))
from unnest(array['source_documents', 'extraction_runs', 'claims', 'taxonomy_terms', 'event_terms', 'person_terms']) t;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000010e01", "role": "authenticated"}', true);
select throws_ok(format('select 1 from public.%I', t), '42501', null, format('editor는 %s를 읽을 수 없다', t))
from unnest(array['source_documents', 'extraction_runs', 'claims', 'taxonomy_terms', 'event_terms', 'person_terms']) t;
select throws_ok(
  $$ insert into public.claims (event_id, field, source_document_id, excerpt)
     values ('20000000-0000-0000-0000-000000010001', 'time', '30000000-0000-0000-0000-000000010001', 'x') $$,
  '42501', null, 'editor도 근거를 직접 넣을 수 없다 (편집자 도구로만)');
select throws_ok(
  $$ insert into public.source_documents (source_type, title, license) values ('biography', 'x', 'x') $$,
  '42501', null, 'editor도 출처를 직접 넣을 수 없다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000010f01", "role": "authenticated"}', true);
select throws_ok(format('select 1 from public.%I', t), '42501', null, format('reviewer는 %s를 읽을 수 없다', t))
from unnest(array['source_documents', 'claims']) t;
select throws_ok(
  $$ update public.claims set status = 'verified' where id = '50000000-0000-0000-0000-000000010001' $$,
  '42501', null, 'reviewer도 근거 상태를 직접 바꿀 수 없다 (B2-3 함수로만)');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000010c01", "role": "authenticated"}', true);
select throws_ok(format('select 1 from public.%I', t), '42501', null, format('admin은 %s를 읽을 수 없다', t))
from unnest(array['source_documents', 'claims']) t;
reset role;

-- ---- 제약 -----------------------------------------------------------------------
select throws_ok(
  format($$ insert into public.claims (event_id, field, source_document_id, excerpt)
     values ('20000000-0000-0000-0000-000000010001', 'time', '30000000-0000-0000-0000-000000010001', %L) $$, repeat('가', 301)),
  '23514', null, '인용은 300자를 넘을 수 없다');
select lives_ok(
  format($$ insert into public.claims (event_id, field, source_document_id, excerpt)
     values ('20000000-0000-0000-0000-000000010001', 'time', '30000000-0000-0000-0000-000000010001', %L) $$, repeat('가', 300)),
  '인용 300자는 된다');
select throws_ok(
  $$ insert into public.claims (field, source_document_id, excerpt)
     values ('time', '30000000-0000-0000-0000-000000010001', 'x') $$,
  '23514', null, '근거에는 대상이 있어야 한다');
select throws_ok(
  $$ insert into public.claims (person_id, event_id, field, source_document_id, excerpt)
     values ('10000000-0000-0000-0000-000000010001', '20000000-0000-0000-0000-000000010001', 'time',
             '30000000-0000-0000-0000-000000010001', 'x') $$,
  '23514', null, '근거의 대상은 하나뿐이다');
select throws_ok(
  $$ insert into public.source_documents (source_type, title, license) values ('blog', 'x', 'x') $$,
  '23514', null, '정해진 출처 종류만 쓴다');
select throws_ok(
  $$ insert into public.source_documents (source_type, title, license, url) values ('article', 'x', 'x', 'javascript:alert(1)') $$,
  '23514', null, 'URL은 http(s)만');
select throws_ok(
  $$ insert into public.extraction_runs (source_document_id, model, prompt_version, status, started_at, finished_at)
     values ('30000000-0000-0000-0000-000000010001', 'm', 'p', 'succeeded', now(), now() - interval '1 minute') $$,
  '23514', null, '추출 실행은 시작보다 먼저 끝날 수 없다');

-- 근거 내용은 바꿀 수 없고, 상태만 바뀐다
select throws_ok(
  $$ update public.claims set excerpt = '바꾼 인용' where id = '50000000-0000-0000-0000-000000010001' $$,
  '55000', null, '근거 인용을 바꿀 수 없다');
select throws_ok(
  $$ update public.claims set event_id = null, person_id = '10000000-0000-0000-0000-000000010001'
     where id = '50000000-0000-0000-0000-000000010001' $$,
  '55000', null, '근거 대상을 바꿀 수 없다');
select lives_ok(
  $$ update public.claims set status = 'verified', reviewed_at = now() where id = '50000000-0000-0000-0000-000000010001' $$,
  '근거 상태는 바꿀 수 있다 (편집자 도구·검토 함수 경로)');

-- 선택지 모양
select throws_ok(
  $$ insert into public.event_choices (event_id, options) values ('20000000-0000-0000-0000-000000010001', '[]') $$,
  '23514', null, '선택지는 1개 이상');
select throws_ok(
  $$ insert into public.event_choices (event_id, options) values ('20000000-0000-0000-0000-000000010001', '[{"label": "x"}]') $$,
  '23514', null, '선택지마다 chosen이 있어야 한다');

select * from finish();
rollback;
