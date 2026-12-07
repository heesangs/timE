-- B2-3 (A): 근거 채택, 편집자의 근거·분류어 입력, 승인 조건(근거 필수, 참여자 기준 D12, 정정 요청 제3자),
-- 공개 철회 사유, 반려 사유 전달. docs/DATABASE.md 4.4·4.5·6.2·7.3절, ADR-017·018. 인물과 자료는 모두 허구다.
begin;
select plan(54);

-- e1·e2: editor, x: editor+reviewer, r1·r2·r3: reviewer, u: 역할 없음(self 소유)
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000013e01', 'e1@example.test'),
  ('00000000-0000-0000-0000-000000013e02', 'e2@example.test'),
  ('00000000-0000-0000-0000-000000013a01', 'x@example.test'),
  ('00000000-0000-0000-0000-000000013f01', 'r1@example.test'),
  ('00000000-0000-0000-0000-000000013f02', 'r2@example.test'),
  ('00000000-0000-0000-0000-000000013f03', 'r3@example.test'),
  ('00000000-0000-0000-0000-000000013b01', 'u@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-000000013e01', 'editor'),
  ('00000000-0000-0000-0000-000000013e02', 'editor'),
  ('00000000-0000-0000-0000-000000013a01', 'editor'),
  ('00000000-0000-0000-0000-000000013a01', 'reviewer'),
  ('00000000-0000-0000-0000-000000013f01', 'reviewer'),
  ('00000000-0000-0000-0000-000000013f02', 'reviewer'),
  ('00000000-0000-0000-0000-000000013f03', 'reviewer');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000013b01', 'self', '00000000-0000-0000-0000-000000013b01', '1990-01-01', 'day');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title)
values ('20000000-0000-0000-0000-000000013b01', '10000000-0000-0000-0000-000000013b01', 'past', 'memory', 'age', 20, '나의 기억');
insert into public.taxonomy_terms (taxonomy_version, facet, slug, label) values
  (1, 'value', 'fictional-a', '허구 가'), (1, 'value', 'fictional-b', '허구 나'),
  (1, 'theme', 'fictional-c', '허구 다'), (1, 'theme', 'fictional-d', '허구 라');

create function pg_temp.login(p_uid text) returns void language sql as $f$
  select set_config('request.jwt.claims', format('{"sub": "%s", "role": "authenticated"}', p_uid), true);
$f$;
create function pg_temp.term(p_slug text) returns int language sql security definer as $f$
  select id from public.taxonomy_terms where slug = p_slug;
$f$;
-- 기본 권한 회수로 새 함수의 public 실행 권한이 없으므로, 테스트 도우미만 로그인 역할에 연다 (rollback으로 사라진다).
grant execute on function pg_temp.login(text), pg_temp.term(text) to authenticated;

-- AI 역할은 채택·승인 함수를 실행할 수 없다
select ok(not has_function_privilege('ingestion_writer', 'public.review_claim(uuid, text, text)', 'execute'),
          '수집 워커는 근거를 채택할 수 없다');
select ok(not has_function_privilege('ingestion_writer', 'public.review_approve(text, uuid)', 'execute'),
          '수집 워커는 승인할 수 없다');

-- ---- 작업본 준비 (e1) -------------------------------------------------------------
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
select set_config('t.d', public.create_public_person('허구 사망 인물', 'fictional-dead-13', '1879-01-01', 'year', '1955-01-01', 'year')::text, true);
select set_config('t.l', public.create_public_person('허구 생존 인물', 'fictional-living-13', '1990-01-01', 'year')::text, true);
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title) values
  (current_setting('t.d')::uuid, 'past', 'turning_point', 'date', '1914-01-01', 'year', '허구의 전환점'),
  (current_setting('t.d')::uuid, 'past', 'failure', 'date', '1920-01-01', 'year', '허구의 실패'),
  (current_setting('t.l')::uuid, 'past', 'choice', 'date', '2015-01-01', 'year', '허구의 선택');
select set_config('t.de', (select id::text from public.life_events where title = '허구의 전환점'), true);
select set_config('t.df', (select id::text from public.life_events where title = '허구의 실패'), true);
select set_config('t.le', (select id::text from public.life_events where title = '허구의 선택'), true);
insert into public.event_choices (event_id, options, rationale)
values (current_setting('t.de')::uuid, '[{"label": "남기", "chosen": false}, {"label": "떠나기", "chosen": true}]', '허구의 이유');

-- ---- 편집자 입력 ---------------------------------------------------------------------
select pg_temp.login('00000000-0000-0000-0000-000000013b01');
select throws_ok($$ select public.add_source_document('biography', '허구 평전', 'fictional') $$,
                 '42501', null, '역할이 없으면 출처를 넣을 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
select lives_ok($$ select set_config('t.s', public.add_source_document('biography', '허구 평전', 'fictional', '허구 저자')::text, true) $$,
                'editor는 출처를 넣는다');
select throws_ok($$ select public.add_source_document('blog', '허구 블로그', 'fictional') $$,
                 '23514', null, '정해진 출처 종류만');

create function pg_temp.claim(p_target text, p_id text, p_field text) returns uuid language sql as $f$
  select public.add_claim(p_target, p_id::uuid, p_field, current_setting('t.s')::uuid, '허구 인용 ' || p_field, '1쪽');
$f$;
grant execute on function pg_temp.claim(text, text, text) to authenticated;
select lives_ok($$ select set_config('t.c_birth', pg_temp.claim('person', current_setting('t.d'), 'birth')::text, true) $$,
                'editor는 인물 근거를 넣는다');
reset role;
select is((select extracted_by || ':' || status from public.claims where id = current_setting('t.c_birth')::uuid),
          'human:proposed', '편집자가 넣은 근거는 human·proposed');
set local role authenticated;
select throws_ok($$ select pg_temp.claim('event', current_setting('t.de'), 'feeling') $$,
                 '23514', null, '근거 field는 정해진 값만');
select throws_ok($$ select pg_temp.claim('event', '20000000-0000-0000-0000-000000013b01', 'time') $$,
                 'P0002', null, 'self 사건에는 근거를 넣을 수 없다 (없음으로 답한다)');
select pg_temp.login('00000000-0000-0000-0000-000000013b01');
select throws_ok($$ select public.add_claim('event', current_setting('t.de')::uuid, 'time', current_setting('t.s')::uuid, 'x') $$,
                 '42501', null, '역할이 없으면 근거를 넣을 수 없다');

-- 나머지 근거 (e1)
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
select set_config('t.c_death', pg_temp.claim('person', current_setting('t.d'), 'death')::text, true);
select set_config('t.c_de_time', pg_temp.claim('event', current_setting('t.de'), 'time')::text, true);
select set_config('t.c_de_why', pg_temp.claim('event', current_setting('t.de'), 'choice.rationale')::text, true);
select set_config('t.c_df_time', pg_temp.claim('event', current_setting('t.df'), 'time')::text, true);
select set_config('t.c_l_birth', pg_temp.claim('person', current_setting('t.l'), 'birth')::text, true);
select set_config('t.c_le_time', pg_temp.claim('event', current_setting('t.le'), 'time')::text, true);

-- ---- 근거 채택 ---------------------------------------------------------------------
select throws_ok($$ select public.review_claim(current_setting('t.c_birth')::uuid, 'verified') $$,
                 '42501', null, 'editor는 근거를 채택할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select throws_ok($$ select public.review_claim(current_setting('t.c_birth')::uuid, 'approved') $$,
                 '22023', null, '결정은 verified·superseded·rejected만');
select throws_ok($$ select public.review_claim(current_setting('t.c_birth')::uuid, 'rejected') $$,
                 '22023', null, '근거를 틀렸다고 할 때는 사유가 필요하다');
select throws_ok($$ select public.review_claim(gen_random_uuid(), 'verified') $$, 'P0002', null, '없는 근거');

-- ---- 근거 필수 ---------------------------------------------------------------------
select throws_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$,
                 '55000', 'missing verified evidence: birth, death', '생몰일 근거가 채택되지 않으면 승인할 수 없다');
select lives_ok($$ select public.review_claim(current_setting('t.c_birth')::uuid, 'verified') $$, 'reviewer는 근거를 채택한다');
reset role;
select is((select status || ':' || reviewed_by from public.claims where id = current_setting('t.c_birth')::uuid),
          'verified:00000000-0000-0000-0000-000000013f01', '채택한 사람이 기록된다');
set local role authenticated;
select throws_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$,
                 '55000', 'missing verified evidence: death', '사망일 근거도 필요하다');
select public.review_claim(current_setting('t.c_death')::uuid, 'verified');
select lives_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$, '생몰일 근거가 있으면 승인된다');

select throws_ok($$ select public.review_approve('event', current_setting('t.de')::uuid) $$,
                 '55000', 'missing verified evidence: choice.rationale, time', '사건은 시점 근거, 선택 이유가 있으면 그 근거도 필요하다');
select public.review_claim(current_setting('t.c_de_time')::uuid, 'verified');
select throws_ok($$ select public.review_approve('event', current_setting('t.de')::uuid) $$,
                 '55000', 'missing verified evidence: choice.rationale', '선택 이유 근거가 없으면 승인할 수 없다');
select public.review_claim(current_setting('t.c_de_why')::uuid, 'superseded');
select throws_ok($$ select public.review_approve('event', current_setting('t.de')::uuid) $$,
                 '55000', 'missing verified evidence: choice.rationale', '밀려난 근거는 채택이 아니다');
select public.review_claim(current_setting('t.c_de_why')::uuid, 'verified');
select lives_ok($$ select set_config('t.de_v1', public.review_approve('event', current_setting('t.de')::uuid)::text, true) $$,
                '필요한 근거가 모두 채택되면 승인된다');
select public.review_claim(current_setting('t.c_df_time')::uuid, 'verified');
select public.review_claim(current_setting('t.c_l_birth')::uuid, 'verified');
select public.review_claim(current_setting('t.c_le_time')::uuid, 'verified');

-- 승인된 사건에 근거를 더하면 다시 검토로 간다
select pg_temp.login('00000000-0000-0000-0000-000000013e02');
select lives_ok($$ select pg_temp.claim('event', current_setting('t.de'), 'time') $$, '다른 editor도 근거를 더한다');
reset role;
select is((select draft_status || ':' || last_editor_profile_id || ':' || (published_version_id::text = current_setting('t.de_v1'))::text
           from public.life_events where id = current_setting('t.de')::uuid),
          'in_review:00000000-0000-0000-0000-000000013e02:true', '근거를 더하면 in_review, 마지막 편집자 기록, 공개 버전 유지');
select is((select contributor_ids from public.life_events where id = current_setting('t.de')::uuid),
          array['00000000-0000-0000-0000-000000013e02']::uuid[], '승인 뒤 참여자는 새로 고친 사람부터 다시 쌓인다');

-- ---- 참여자 기준 D12 ----------------------------------------------------------------
-- e1이 쓴 살아 있는 인물의 사건을 x가 고치고, 다시 e1이 고친다 → 작성자·마지막 편집자는 e1이지만 x도 참여자다
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013a01');
update public.life_events set summary = 'x가 고침' where id = current_setting('t.le')::uuid;
update public.people set display_name = '허구 생존 인물 (x)' where id = current_setting('t.l')::uuid;
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
update public.life_events set summary = 'e1이 다시 고침' where id = current_setting('t.le')::uuid;
update public.people set display_name = '허구 생존 인물' where id = current_setting('t.l')::uuid;
reset role;
select is((select author_profile_id || ':' || last_editor_profile_id || ':' || array_to_string(contributor_ids, ',')
           from public.life_events where id = current_setting('t.le')::uuid),
          '00000000-0000-0000-0000-000000013e01:00000000-0000-0000-0000-000000013e01:'
          || '00000000-0000-0000-0000-000000013e01,00000000-0000-0000-0000-000000013a01',
          '참여자 목록에 작성자와 고친 사람이 모두 남는다');
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013a01');
select throws_ok($$ select public.review_approve('person', current_setting('t.l')::uuid) $$, '42501', null,
                 'D12: 살아 있는 인물은 중간에 고친 사람도 승인할 수 없다');
select throws_ok($$ select public.review_approve('event', current_setting('t.le')::uuid) $$, '42501', null,
                 'D12: 살아 있는 인물의 사건은 중간에 고친 사람도 승인할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select lives_ok($$ select public.review_approve('person', current_setting('t.l')::uuid) $$, '참여하지 않은 reviewer는 승인한다');
select lives_ok($$ select public.review_approve('event', current_setting('t.le')::uuid) $$, '참여하지 않은 reviewer는 사건도 승인한다');
reset role;
select is((select contributor_ids from public.life_events where id = current_setting('t.le')::uuid),
          '{}'::uuid[], '승인되면 참여자 목록을 비운다');

-- ---- 정정 요청은 제3자가 판단한다 ------------------------------------------------------
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select set_config('t.df_v1', public.review_approve('event', current_setting('t.df')::uuid)::text, true);
select pg_temp.login('00000000-0000-0000-0000-000000013f02');
select lives_ok($$ select public.mark_disputed('event', current_setting('t.df')::uuid, '허구의 정정 요청') $$, 'r2가 정정 요청을 처리한다');
-- 작성자가 고쳐서 다시 검토로 보내도 정정 요청 표시는 남는다
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
update public.life_events set summary = '정정 반영' where id = current_setting('t.df')::uuid;
reset role;
select is((select draft_status || ':' || (disputed_at is not null)::text from public.life_events where id = current_setting('t.df')::uuid),
          'in_review:true', '고쳐도 정정 요청 표시(disputed_at)는 남는다');
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select throws_ok($$ select public.review_approve('event', current_setting('t.df')::uuid) $$, '42501', null,
                 '정정 요청: 직전 승인자는 다시 승인할 수 없다');
-- 사망한 인물의 일반 사건이라 평소에는 자기 승인이 되지만, 정정 요청 중에는 고친 사람도 승인할 수 없다
select pg_temp.login('00000000-0000-0000-0000-000000013a01');
update public.life_events set summary = '정정 반영 (x)' where id = current_setting('t.df')::uuid;
select throws_ok($$ select public.review_approve('event', current_setting('t.df')::uuid) $$, '42501', null,
                 '정정 요청: 고친 사람(참여자)은 다시 승인할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000013f03');
select lives_ok($$ select public.review_approve('event', current_setting('t.df')::uuid) $$, '정정 요청: 다른 reviewer는 다시 승인한다');
reset role;
select is((select draft_status || ':' || (disputed_at is null)::text from public.life_events where id = current_setting('t.df')::uuid),
          'verified:true', '다시 승인되면 정정 요청 표시를 지운다');
set local role authenticated;

-- ---- 공개 철회 사유 ------------------------------------------------------------------
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select throws_ok($$ select public.unpublish('event', current_setting('t.df')::uuid) $$, '22023', null, '공개 인물 철회에는 사유가 필요하다');
select lives_ok($$ select public.unpublish('event', current_setting('t.df')::uuid, '허구의 철회 사유') $$, '사유와 함께 철회한다');
reset role;
select is((select detail ->> 'reason' from public.audit_log where action = 'unpublish' and target_id = current_setting('t.df')::uuid),
          '허구의 철회 사유', '철회 사유가 감사 기록에 남는다');
set local role authenticated;
select pg_temp.login('00000000-0000-0000-0000-000000013b01');
select lives_ok($$ select public.unpublish('event', '20000000-0000-0000-0000-000000013b01') $$, 'self는 사유 없이 철회한다');

-- ---- 반려 사유 전달 ------------------------------------------------------------------
select pg_temp.login('00000000-0000-0000-0000-000000013f01');
select public.review_reject('event', current_setting('t.de')::uuid, '허구의 반려 사유');
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
select is((select string_agg(action || ':' || title || ':' || reason, ', ' order by action)
           from public.my_review_feedback() where target_id = current_setting('t.de')::uuid),
          'review_reject:허구의 전환점:허구의 반려 사유', '작성자는 반려 사유를 받는다');
select is((select count(*)::int from public.my_review_feedback() where target_id = current_setting('t.df')::uuid),
          1, '작성자는 정정 요청 사유도 받는다');
select pg_temp.login('00000000-0000-0000-0000-000000013e02');
select is((select count(*)::int from public.my_review_feedback() where target_id = current_setting('t.de')::uuid),
          1, '근거를 더한 참여자도 반려 사유를 받는다');
select is((select count(*)::int from public.my_review_feedback() where target_id = current_setting('t.df')::uuid),
          0, '참여하지 않은 항목의 사유는 받지 않는다');
select pg_temp.login('00000000-0000-0000-0000-000000013b01');
select is((select count(*)::int from public.my_review_feedback()), 0, '역할이 없는 사용자는 받을 것이 없다');
select is(
  (select array_agg(a order by n) from unnest((select proargnames from pg_catalog.pg_proc p
     join pg_catalog.pg_namespace s on s.oid = p.pronamespace
     where s.nspname = 'public' and p.proname = 'my_review_feedback')) with ordinality u(a, n)),
  array['target', 'target_id', 'title', 'action', 'reason', 'at'], '반려 사유에 검토자는 나오지 않는다');

-- ---- 분류어 일괄 설정 -------------------------------------------------------------------
select throws_ok(format($$ select public.set_event_terms(%L, '[{"term_id": %s}]') $$,
                        current_setting('t.df'), pg_temp.term('fictional-a')),
                 '42501', null, '역할이 없으면 분류어를 정할 수 없다');
select pg_temp.login('00000000-0000-0000-0000-000000013e01');
select lives_ok(format($$ select public.set_event_terms(%L, '[{"term_id": %s, "weight": 0.5}, {"term_id": %s}]') $$,
                       current_setting('t.df'), pg_temp.term('fictional-a'), pg_temp.term('fictional-c')),
                'editor는 사건 분류어를 정한다');
select throws_ok(format($$ select public.set_event_terms(%L, '[{"term_id": %s}, {"term_id": %s}, {"term_id": %s}, {"term_id": %s}]') $$,
                        current_setting('t.df'), pg_temp.term('fictional-a'), pg_temp.term('fictional-b'),
                        pg_temp.term('fictional-c'), pg_temp.term('fictional-d')),
                 '23514', null, '분류어는 최대 3개');
select throws_ok(format($$ select public.set_event_terms('20000000-0000-0000-0000-000000013b01', '[{"term_id": %s}]') $$,
                        pg_temp.term('fictional-a')),
                 'P0002', null, 'self 사건에는 분류어를 정할 수 없다');
select lives_ok(format($$ select public.set_person_terms(%L, '[{"term_id": %s, "claim_id": "%s"}]') $$,
                       current_setting('t.d'), pg_temp.term('fictional-b'), current_setting('t.c_de_time')),
                'editor는 인물 분류어를 정한다 (근거는 그 인물 사건의 claim)');
reset role;
select is((select string_agg(t.slug || ':' || et.weight, ', ' order by t.slug)
           from public.event_terms et join public.taxonomy_terms t on t.id = et.term_id
           where et.event_id = current_setting('t.df')::uuid),
          'fictional-a:0.5, fictional-c:1', '실패한 일괄 설정은 되돌려지고 앞서 정한 분류어가 남는다');

select * from finish();
rollback;
