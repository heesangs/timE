-- 선택(event_choices)과 분류어 연결(event_terms, person_terms). docs/DATABASE.md 4.2·4.3·7.2절, docs/TAXONOMY.md.
-- 선택은 사건을 고칠 수 있는 사람만, self가 아닌 choice·turning_point 사건에만 단다.
-- 선택·분류어가 바뀌면 부모를 다시 검토한다(ai_extracted는 그대로). 인물은 모두 허구다.
begin;
select plan(26);

-- u: 역할 없음(self 소유), e: editor, r: reviewer
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000011b01', 'u@example.test'),
  ('00000000-0000-0000-0000-000000011e01', 'e@example.test'),
  ('00000000-0000-0000-0000-000000011f01', 'r@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000011e01', 'editor'),
  ('00000000-0000-0000-0000-000000011f01', 'reviewer');

insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000011b01', 'self', '00000000-0000-0000-0000-000000011b01', '1990-01-01', 'day');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title)
values ('20000000-0000-0000-0000-000000011b01', '10000000-0000-0000-0000-000000011b01', 'past', 'choice', 'age', 20, '나의 선택');

insert into public.people (id, kind, display_name, birth_on, birth_precision, death_on, death_precision)
values ('10000000-0000-0000-0000-000000011001', 'public_figure', '허구 인물', '1879-01-01', 'year', '1955-01-01', 'year');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title) values
  ('20000000-0000-0000-0000-000000011001', '10000000-0000-0000-0000-000000011001', 'past', 'choice', 'date', '1914-01-01', 'year', '허구의 선택'),
  ('20000000-0000-0000-0000-000000011002', '10000000-0000-0000-0000-000000011001', 'past', 'milestone', 'date', '1905-01-01', 'year', '허구의 이정표'),
  ('20000000-0000-0000-0000-000000011003', '10000000-0000-0000-0000-000000011001', 'past', 'failure', 'date', '1920-01-01', 'year', '허구의 실패');
update public.life_events set draft_status = 'ai_extracted' where id = '20000000-0000-0000-0000-000000011003';

insert into public.source_documents (id, source_type, title, license)
values ('30000000-0000-0000-0000-000000011001', 'biography', '허구 평전', 'fictional');
insert into public.claims (id, event_id, field, source_document_id, excerpt)
values ('50000000-0000-0000-0000-000000011001', '20000000-0000-0000-0000-000000011001', 'term',
        '30000000-0000-0000-0000-000000011001', '스스로 고른 일을 하고 싶었다.');
insert into public.taxonomy_terms (taxonomy_version, facet, slug, label) values
  (1, 'value', 'fictional-a', '허구 가'), (1, 'value', 'fictional-b', '허구 나'),
  (1, 'theme', 'fictional-c', '허구 다'), (1, 'theme', 'fictional-d', '허구 라');
-- 승인에는 채택된 근거가 필요하다(B2-3). 인물의 생몰일과 그 인물 사건마다 채택된 근거를 넣는다(서버 권한).
create function pg_temp.add_evidence(p_person uuid) returns void language plpgsql as $f$
declare sid uuid;
begin
  insert into public.source_documents (source_type, title, license)
  values ('official_record', '허구 연보 (테스트 근거)', 'fictional') returning id into sid;
  insert into public.claims (person_id, field, source_document_id, excerpt, status)
  select p.id, f, sid, '허구 근거', 'verified'
  from public.people p cross join unnest(array['birth', 'death']) f
  where p.id = p_person and ((f = 'birth' and p.birth_on is not null) or (f = 'death' and p.death_on is not null));
  insert into public.claims (event_id, field, source_document_id, excerpt, status)
  select e.id, f, sid, '허구 근거', 'verified'
  from public.life_events e cross join unnest(array['time', 'choice.rationale', 'choice.outcome']) f
  where e.person_id = p_person and (f = 'time' or e.event_type in ('choice', 'turning_point'));
end;
$f$;
select pg_temp.add_evidence('10000000-0000-0000-0000-000000011001');

create function pg_temp.term(p_slug text) returns int language sql as $f$
  select id from public.taxonomy_terms where slug = p_slug;
$f$;

-- 인물과 선택 사건을 reviewer가 승인해 둔다 (작성자 없음 → 자기 승인 아님)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000011f01", "role": "authenticated"}', true);
select set_config('t.pv', public.review_approve('person', '10000000-0000-0000-0000-000000011001')::text, true);
select set_config('t.ev', public.review_approve('event', '20000000-0000-0000-0000-000000011001')::text, true);

-- ---- 선택: editor ------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000011e01", "role": "authenticated"}', true);
select lives_ok(
  $$ insert into public.event_choices (event_id, options, rationale)
     values ('20000000-0000-0000-0000-000000011001', '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유') $$,
  'editor는 공개 인물의 선택 사건에 선택을 넣을 수 있다');
select is((select count(*)::int from public.event_choices), 1, 'editor는 그 선택을 읽을 수 있다');
select throws_ok(
  $$ insert into public.event_choices (event_id, options)
     values ('20000000-0000-0000-0000-000000011002', '[{"label": "x", "chosen": true}]') $$,
  '22023', null, '선택·전환점 사건이 아니면 선택을 넣을 수 없다');
select throws_ok(
  $$ insert into public.event_choices (event_id, options)
     values ('20000000-0000-0000-0000-000000011b01', '[{"label": "x", "chosen": true}]') $$,
  '42501', null, 'editor도 다른 사용자의 self 사건에는 선택을 넣을 수 없다');
select throws_ok(
  $$ delete from public.event_choices where event_id = '20000000-0000-0000-0000-000000011001' $$,
  '42501', null, '선택을 지울 수 없다');
select throws_ok(
  $$ insert into public.event_terms (event_id, term_id) values ('20000000-0000-0000-0000-000000011001', 1) $$,
  '42501', null, 'editor도 분류어를 직접 넣을 수 없다 (편집자 도구로만)');
reset role;

select is((select draft_status || ':' || (published_version_id::text = current_setting('t.ev'))::text || ':' || last_editor_profile_id::text
           from public.life_events where id = '20000000-0000-0000-0000-000000011001'),
          'in_review:true:00000000-0000-0000-0000-000000011e01',
          '선택을 넣으면 사건은 in_review, 공개 버전 유지, 마지막 편집자 = editor');

-- 다시 승인한 뒤 선택만 고쳐도 다시 검토로 간다
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000011f01", "role": "authenticated"}', true);
select set_config('t.ev2', public.review_approve('event', '20000000-0000-0000-0000-000000011001')::text, true);
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000011e01", "role": "authenticated"}', true);
select lives_ok(
  $$ update public.event_choices set outcome = '허구의 결과' where event_id = '20000000-0000-0000-0000-000000011001' $$,
  'editor는 선택을 고칠 수 있다');
select throws_ok(
  $$ update public.event_choices set event_id = '20000000-0000-0000-0000-000000011003' where event_id = '20000000-0000-0000-0000-000000011001' $$,
  '42501', null, '선택의 사건을 바꿀 수 없다');
reset role;
select is((select draft_status || ':' || (published_version_id::text = current_setting('t.ev2'))::text
           from public.life_events where id = '20000000-0000-0000-0000-000000011001'),
          'in_review:true', '선택을 고치면 in_review, 직전 공개 버전 유지');

-- ---- 선택: 다른 사용자 -----------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000011b01", "role": "authenticated"}', true);
select is((select count(*)::int from public.event_choices), 0, '역할이 없으면 공개 인물의 선택을 읽을 수 없다');
select throws_ok(
  $$ insert into public.event_choices (event_id, options)
     values ('20000000-0000-0000-0000-000000011001', '[{"label": "x", "chosen": true}]') $$,
  '42501', null, '역할이 없으면 공개 인물 사건에 선택을 넣을 수 없다');
select throws_ok(
  $$ insert into public.event_choices (event_id, options)
     values ('20000000-0000-0000-0000-000000011b01', '[{"label": "x", "chosen": true}]') $$,
  '42501', null, '자기 self 사건에도 아직 선택을 달 수 없다 (D8 이후)');
select is(
  (select count(*)::int from public.event_choices where event_id = '20000000-0000-0000-0000-000000011001'),
  0, '고칠 수 없는 사건의 선택은 보이지 않는다');
reset role;

-- ---- 분류어 (편집자 도구·워커 경로: postgres로 넣는다) ---------------------------------------
select lives_ok(
  $$ insert into public.event_terms (event_id, term_id)
     select '20000000-0000-0000-0000-000000011002', pg_temp.term(s) from unnest(array['fictional-a', 'fictional-b', 'fictional-c']) s $$,
  '사건에 분류어 3개를 달 수 있다');
select throws_ok(
  $$ insert into public.event_terms (event_id, term_id) values ('20000000-0000-0000-0000-000000011002', pg_temp.term('fictional-d')) $$,
  '23514', null, '사건 분류어는 최대 3개');
select lives_ok(
  $$ update public.event_terms set weight = 0.5 where event_id = '20000000-0000-0000-0000-000000011002' and term_id = pg_temp.term('fictional-c') $$,
  '3개인 사건의 분류어 가중치는 고칠 수 있다');
select throws_ok(
  $$ insert into public.event_terms (event_id, term_id, claim_id)
     values ('20000000-0000-0000-0000-000000011003', pg_temp.term('fictional-a'), '50000000-0000-0000-0000-000000011001') $$,
  '22023', null, '분류어 근거는 같은 사건의 claim이어야 한다');
select throws_ok(
  $$ insert into public.event_terms (event_id, term_id) values ('20000000-0000-0000-0000-000000011b01', pg_temp.term('fictional-a')) $$,
  '42501', null, 'self 사건에는 분류어를 달 수 없다');
select lives_ok(
  $$ insert into public.event_terms (event_id, term_id) values ('20000000-0000-0000-0000-000000011003', pg_temp.term('fictional-a')) $$,
  'AI 작업본 사건에 분류어를 단다');
select is((select draft_status from public.life_events where id = '20000000-0000-0000-0000-000000011003'),
          'ai_extracted', 'AI 작업본은 분류어를 달아도 ai_extracted로 남는다');

select lives_ok(
  $$ insert into public.person_terms (person_id, term_id, claim_id)
     values ('10000000-0000-0000-0000-000000011001', pg_temp.term('fictional-a'), '50000000-0000-0000-0000-000000011001') $$,
  '인물 분류어의 근거로 그 인물 사건의 claim을 쓸 수 있다');
select is((select draft_status || ':' || (published_version_id::text = current_setting('t.pv'))::text
           from public.people where id = '10000000-0000-0000-0000-000000011001'),
          'in_review:true', '인물 분류어가 바뀌면 인물은 in_review, 공개 버전 유지');
select throws_ok(
  $$ insert into public.person_terms (person_id, term_id) values ('10000000-0000-0000-0000-000000011b01', pg_temp.term('fictional-a')) $$,
  '42501', null, 'self Person에는 분류어를 달 수 없다');
select lives_ok(
  $$ delete from public.event_terms where event_id = '20000000-0000-0000-0000-000000011001' $$,
  '(편집자 도구 경로) 분류어 삭제');
select is((select count(*)::int from public.event_terms where event_id = '20000000-0000-0000-0000-000000011002'),
          3, '다른 사건의 분류어는 그대로');

select * from finish();
rollback;
