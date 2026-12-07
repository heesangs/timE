-- 승인 스냅샷(claim_ids, choice_snapshot, terms_snapshot)과 공개 출처 함수 event_sources.
-- docs/DATABASE.md 3.3·4.4·4.5·7.3·7.6절, ADR-011·014. 인물과 자료는 모두 허구다.
begin;
select plan(25);

-- r: reviewer, u: 역할 없음
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000012f01', 'r@example.test'),
  ('00000000-0000-0000-0000-000000012b01', 'u@example.test');
insert into public.profile_roles (profile_id, role) values ('00000000-0000-0000-0000-000000012f01', 'reviewer');

insert into public.people (id, kind, display_name, slug, birth_on, birth_precision, death_on, death_precision, visibility)
values ('10000000-0000-0000-0000-000000012001', 'public_figure', '허구 인물', 'fictional-sources',
        '1879-01-01', 'year', '1955-01-01', 'year', 'public');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title, visibility) values
  ('20000000-0000-0000-0000-000000012001', '10000000-0000-0000-0000-000000012001', 'past', 'turning_point', 'date', '1914-01-01', 'year', '허구의 전환점', 'public'),
  ('20000000-0000-0000-0000-000000012002', '10000000-0000-0000-0000-000000012001', 'past', 'achievement', 'date', '1930-01-01', 'year', '허구의 성취', 'public');

insert into public.source_documents (id, source_type, title, author, url, published_on, license, content_hash) values
  ('30000000-0000-0000-0000-000000012001', 'biography', '허구 평전', '허구 저자', 'https://example.test/bio', '1960-01-01', 'fictional', 'hash-120-1'),
  ('30000000-0000-0000-0000-000000012002', 'official_record', '허구 연보', null, null, null, 'fictional', null);
insert into public.extraction_runs (id, source_document_id, model, prompt_version, status, started_at, finished_at)
values ('40000000-0000-0000-0000-000000012001', '30000000-0000-0000-0000-000000012001', 'fictional-model', 'p1', 'succeeded', now(), now());
-- 사건 근거: 채택(0a 시점, 0c 선택 이유), 밀려남(0b), 제안(10). 인물 근거: 채택(0d 출생, 0e 사망). 성취 사건: 채택(0f)
-- 승인에는 채택된 근거가 필요하다(B2-3): 시점, 선택 이유, 생몰일.
insert into public.claims (id, event_id, person_id, field, source_document_id, locator, excerpt, extracted_by, extraction_run_id, confidence, status) values
  ('50000000-0000-0000-0000-00000001200a', '20000000-0000-0000-0000-000000012001', null, 'time', '30000000-0000-0000-0000-000000012001', '14쪽', '1914년 여름 회사를 그만두었다.', 'ai', '40000000-0000-0000-0000-000000012001', 0.8, 'verified'),
  ('50000000-0000-0000-0000-00000001200b', '20000000-0000-0000-0000-000000012001', null, 'time', '30000000-0000-0000-0000-000000012002', '연보', '1913년 회사를 그만두었다.', 'human', null, null, 'superseded'),
  ('50000000-0000-0000-0000-00000001200c', '20000000-0000-0000-0000-000000012001', null, 'choice.rationale', '30000000-0000-0000-0000-000000012001', '15쪽', '스스로 고른 일을 하고 싶었다.', 'human', null, null, 'verified'),
  ('50000000-0000-0000-0000-00000001200d', null, '10000000-0000-0000-0000-000000012001', 'birth', '30000000-0000-0000-0000-000000012002', '연보', '1879년에 태어났다.', 'human', null, null, 'verified'),
  ('50000000-0000-0000-0000-00000001200e', null, '10000000-0000-0000-0000-000000012001', 'death', '30000000-0000-0000-0000-000000012002', '연보', '1955년 세상을 떠났다.', 'human', null, null, 'verified'),
  ('50000000-0000-0000-0000-00000001200f', '20000000-0000-0000-0000-000000012002', null, 'time', '30000000-0000-0000-0000-000000012002', '연보', '1930년 상을 받았다.', 'human', null, null, 'verified'),
  ('50000000-0000-0000-0000-000000012010', '20000000-0000-0000-0000-000000012001', null, 'time', '30000000-0000-0000-0000-000000012002', '연보', '1914년 회사를 떠났다.', 'human', null, null, 'proposed');
insert into public.event_choices (event_id, options, rationale)
values ('20000000-0000-0000-0000-000000012001', '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유');
insert into public.taxonomy_terms (taxonomy_version, facet, slug, label) values
  (1, 'value', 'fictional-freedom', '허구 자유'), (1, 'theme', 'fictional-migration', '허구 이주');
insert into public.event_terms (event_id, term_id, weight)
select '20000000-0000-0000-0000-000000012001', id, case when facet = 'value' then 1 else 0.5 end from public.taxonomy_terms
where slug in ('fictional-freedom', 'fictional-migration');
insert into public.person_terms (person_id, term_id) select '10000000-0000-0000-0000-000000012001', id
from public.taxonomy_terms where slug = 'fictional-freedom';

-- 승인 전: 출처가 나오지 않는다
set local role anon;
select is((select count(*)::int from public.event_sources('20000000-0000-0000-0000-000000012001')), 0,
          '승인 전 사건의 출처는 나오지 않는다');
reset role;

-- reviewer가 인물과 두 사건을 승인한다
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000012f01", "role": "authenticated"}', true);
select set_config('t.pv', public.review_approve('person', '10000000-0000-0000-0000-000000012001')::text, true);
select set_config('t.ev', public.review_approve('event', '20000000-0000-0000-0000-000000012001')::text, true);
select set_config('t.ev2', public.review_approve('event', '20000000-0000-0000-0000-000000012002')::text, true);
reset role;

-- ---- 승인 스냅샷 -------------------------------------------------------------------
select is((select claim_ids from public.life_event_versions where id = current_setting('t.ev')::uuid),
          array['50000000-0000-0000-0000-00000001200a', '50000000-0000-0000-0000-00000001200c']::uuid[],
          '사건 버전에는 채택된 근거만 고정된다 (밀려남·제안은 빠짐)');
select is((select choice_snapshot from public.life_event_versions where id = current_setting('t.ev')::uuid),
          '{"options": [{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}], "rationale": "허구의 이유", "outcome": null}'::jsonb,
          '선택이 고정된다');
select is((select terms_snapshot from public.life_event_versions where id = current_setting('t.ev')::uuid),
          '[{"facet": "theme", "slug": "fictional-migration", "label": "허구 이주", "weight": 0.5},
            {"facet": "value", "slug": "fictional-freedom", "label": "허구 자유", "weight": 1}]'::jsonb,
          '분류어가 고정된다 (facet, slug 순)');
select is((select coalesce(choice_snapshot::text, 'null') || ':' || terms_snapshot::text
           from public.life_event_versions where id = current_setting('t.ev2')::uuid),
          'null:[]', '선택·분류어가 없는 사건은 빈 값');
select is((select claim_ids from public.person_versions where id = current_setting('t.pv')::uuid),
          array['50000000-0000-0000-0000-00000001200d', '50000000-0000-0000-0000-00000001200e']::uuid[],
          '인물 버전에는 인물의 채택된 근거가 고정된다');
select is((select terms_snapshot from public.person_versions where id = current_setting('t.pv')::uuid),
          '[{"facet": "value", "slug": "fictional-freedom", "label": "허구 자유", "weight": 1}]'::jsonb,
          '인물 분류어가 고정된다');
select is((select (detail ->> 'claims')::int from public.audit_log
           where action = 'review_approve' and target_id = '20000000-0000-0000-0000-000000012001'),
          2, '감사 기록에 고정한 근거 개수가 남는다');

-- ---- event_sources: 반환 열 ---------------------------------------------------------
select is(
  (select array_agg(a order by n) from unnest((select proargnames from pg_catalog.pg_proc p
     join pg_catalog.pg_namespace s on s.oid = p.pronamespace
     where s.nspname = 'public' and p.proname = 'event_sources')) with ordinality u(a, n) where a <> 'p_event'),
  array['source_type', 'title', 'author', 'url', 'published_on', 'excerpt'],
  '반환 열은 출처 종류·제목·저자·URL·발행일·인용뿐 (신뢰도·모델·위치·상태 없음)');

set local role anon;
select is(
  (select array_agg(row(source_type, title, author, url, published_on, excerpt)::text)
   from public.event_sources('20000000-0000-0000-0000-000000012001')),
  array[row('biography', '허구 평전', '허구 저자', 'https://example.test/bio', '1960-01-01'::date, '1914년 여름 회사를 그만두었다.')::text,
        row('biography', '허구 평전', '허구 저자', 'https://example.test/bio', '1960-01-01'::date, '스스로 고른 일을 하고 싶었다.')::text],
  'anon이 공개 사건의 채택된 출처를 승인 때 순서대로 읽는다');
select is((select string_agg(title || ':' || excerpt, ', ') from public.event_sources('20000000-0000-0000-0000-000000012002')),
          '허구 연보:1930년 상을 받았다.', '사건마다 자기 근거의 출처만 나온다');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000012b01", "role": "authenticated"}', true);
select is((select count(*)::int from public.event_sources('20000000-0000-0000-0000-000000012001')), 2,
          '로그인한 일반 사용자도 읽는다');
reset role;

-- ---- 승인 뒤 작업본이 바뀌어도 공개 결과는 그대로 -----------------------------------------
insert into public.claims (event_id, field, source_document_id, excerpt, status)
values ('20000000-0000-0000-0000-000000012001', 'time', '30000000-0000-0000-0000-000000012002', '새로 채택한 근거.', 'verified');
update public.event_choices set rationale = '바뀐 이유' where event_id = '20000000-0000-0000-0000-000000012001';
select is((select count(*)::int from public.event_sources('20000000-0000-0000-0000-000000012001')), 2,
          '새로 채택한 근거는 다시 승인해야 나온다');
select is((select choice_snapshot ->> 'rationale' from public.life_event_versions where id = current_setting('t.ev')::uuid),
          '허구의 이유', '선택을 고쳐도 공개 버전의 선택은 그대로');
select is((select draft_status from public.life_events where id = '20000000-0000-0000-0000-000000012001'),
          'in_review', '선택을 고치면 사건은 다시 검토 대기');

-- 승인 뒤 틀린 것으로 판정된 근거는 바로 빠진다
update public.claims set status = 'rejected' where id = '50000000-0000-0000-0000-00000001200a';
select is((select string_agg(excerpt, ', ') from public.event_sources('20000000-0000-0000-0000-000000012001')),
          '스스로 고른 일을 하고 싶었다.', 'rejected로 바뀐 근거는 바로 빠진다');
update public.claims set status = 'verified' where id = '50000000-0000-0000-0000-00000001200a';

-- ---- 공개 조건 6개: 하나라도 어긋나면 결과 없음 ------------------------------------------
create function pg_temp.sources_after(p_sql text) returns int language plpgsql as $f$
declare n int;
begin
  execute p_sql;
  select count(*) into n from public.event_sources('20000000-0000-0000-0000-000000012001');
  raise exception 'rollback' using errcode = 'P0001', detail = n::text;
exception when sqlstate 'P0001' then
  get stacked diagnostics p_sql = pg_exception_detail;
  return p_sql::int;
end;
$f$;
select is(pg_temp.sources_after(c), 0, '공개 조건: ' || d) from (values
  ($$update public.life_events set visibility = 'private' where id = '20000000-0000-0000-0000-000000012001'$$, '사건 비공개'),
  ($$update public.life_events set published_version_id = null where id = '20000000-0000-0000-0000-000000012001'$$, '사건 공개 버전 없음'),
  ($$update public.life_events set deleted_at = now() where id = '20000000-0000-0000-0000-000000012001'$$, '사건 삭제'),
  ($$update public.people set visibility = 'private' where id = '10000000-0000-0000-0000-000000012001'$$, '인물 비공개'),
  ($$update public.people set published_version_id = null where id = '10000000-0000-0000-0000-000000012001'$$, '인물 공개 버전 없음'),
  ($$update public.people set deleted_at = now() where id = '10000000-0000-0000-0000-000000012001'$$, '인물 삭제')
) v(c, d);
select is(pg_temp.sources_after('select 1'), 2, '조건을 되돌리면 다시 나온다 (위 검사가 서로 섞이지 않음)');

-- 정정 요청 직후 바로 사라진다
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000012f01", "role": "authenticated"}', true);
select lives_ok($$ select public.mark_disputed('event', '20000000-0000-0000-0000-000000012001', '허구의 정정 요청') $$,
                'reviewer가 정정 요청을 처리한다');
reset role;
set local role anon;
select is((select count(*)::int from public.event_sources('20000000-0000-0000-0000-000000012001')), 0,
          '정정 요청 직후 출처가 바로 사라진다');
reset role;

select * from finish();
rollback;
