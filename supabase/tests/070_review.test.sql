-- 검토 함수: 승인·반려·정정 요청·공개 철회, 그리고 D12(작성자와 승인자 구분). docs/DATABASE.md 4.5·7.3·7.6절,
-- ADR-011·017. 인물은 모두 허구다.
begin;
select plan(43);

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

-- e: editor, r: reviewer, x: editor+reviewer(한 사람이 쓰고 승인하는 경우), u: 역할 없음, a: admin
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000007e1', 'e@example.test'),
  ('00000000-0000-0000-0000-0000000007f1', 'r@example.test'),
  ('00000000-0000-0000-0000-0000000007a1', 'x@example.test'),
  ('00000000-0000-0000-0000-0000000007b1', 'u@example.test'),
  ('00000000-0000-0000-0000-0000000007c1', 'a@example.test'),
  ('00000000-0000-0000-0000-0000000007d1', 'r2@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-0000000007e1', 'editor'),
  ('00000000-0000-0000-0000-0000000007f1', 'reviewer'),
  ('00000000-0000-0000-0000-0000000007a1', 'editor'),
  ('00000000-0000-0000-0000-0000000007a1', 'reviewer'),
  ('00000000-0000-0000-0000-0000000007c1', 'admin'),
  ('00000000-0000-0000-0000-0000000007d1', 'reviewer');
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision)
values ('10000000-0000-0000-0000-0000000007b1', 'self', '00000000-0000-0000-0000-0000000007b1', '1990-01-01', 'day');
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title, visibility)
values ('20000000-0000-0000-0000-0000000007b1', '10000000-0000-0000-0000-0000000007b1', 'past', 'memory', 'age', 20, '#공개된', 'public');
update public.people set visibility = 'public' where id = '10000000-0000-0000-0000-0000000007b1';

-- ---- 살아 있는 인물 판정 (서울 날짜 기준) ------------------------------------------
select is(private.is_living('1879-01-01', 'year', '1955-01-01'), false, '사망일이 있으면 살아 있지 않다');
select is(private.is_living(null, null, null), true, '출생일을 모르면 살아 있다고 본다');
select is(private.is_living(((now() at time zone 'Asia/Seoul')::date - interval '120 years' + interval '1 day')::date, 'day', null),
          true, '120년 안에 태어났으면 살아 있다');
select is(private.is_living(((now() at time zone 'Asia/Seoul')::date - interval '120 years')::date, 'day', null),
          false, '정확히 120년 전에 태어났으면 살아 있지 않다');
-- 같은 날짜라도 정확도가 낮으면 출생 구간의 끝으로 판단한다 (10년 단위 → 그 10년의 마지막 날)
select is(private.is_living(make_date((extract(year from (now() at time zone 'Asia/Seoul')::date - interval '120 years')::int / 10) * 10, 1, 1), 'day', null),
          false, '10년 단위 시작일을 일 단위로 보면 120년 밖');
select is(private.is_living(make_date((extract(year from (now() at time zone 'Asia/Seoul')::date - interval '120 years')::int / 10) * 10, 1, 1), 'decade', null),
          true, '같은 날짜를 10년 단위로 보면 구간 끝이 120년 안이라 살아 있다고 본다');

-- ---- 작업본 만들기 -----------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007b1", "role": "authenticated"}', true);
select throws_ok($$ select public.create_public_person('허구', null) $$, '42501', null, '역할이 없으면 공개 인물을 만들 수 없다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}', true);
select throws_ok($$ select public.create_public_person('허구', null, null, null, null, null, 'self') $$,
                 '22023', null, 'create_public_person으로 self를 만들 수 없다');
-- x가 쓴 인물: 살아 있는 인물(L)과 사망한 인물(D)
select set_config('t.l', public.create_public_person('허구 생존 인물', 'fictional-living', '1990-01-01', 'year')::text, true);
select set_config('t.d', public.create_public_person('허구 사망 인물', 'fictional-dead', '1879-01-01', 'year', '1955-01-01', 'year')::text, true);
update public.people set visibility = 'public' where id in (current_setting('t.l')::uuid, current_setting('t.d')::uuid);
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title, visibility)
values (current_setting('t.d')::uuid, 'past', 'turning_point', 'date', '1914-01-01', 'year', '허구의 전환점', 'public'),
       (current_setting('t.d')::uuid, 'past', 'loss', 'date', '1920-01-01', 'year', '허구의 민감 사건', 'public');
update public.life_events set sensitive = true where title = '허구의 민감 사건';
select set_config('t.de', (select id::text from public.life_events where title = '허구의 전환점'), true);
select set_config('t.ds', (select id::text from public.life_events where title = '허구의 민감 사건'), true);
-- e가 쓰고 x가 마지막으로 고친 살아 있는 인물의 사건
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}', true);
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title, visibility)
values (current_setting('t.l')::uuid, 'past', 'choice', 'date', '2015-01-01', 'year', '허구의 선택', 'public');
select set_config('t.le', (select id::text from public.life_events where title = '허구의 선택'), true);
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}', true);
update public.life_events set summary = '고침' where id = current_setting('t.le')::uuid;

reset role;
select is((select draft_status || ':' || last_editor_profile_id from public.people where id = current_setting('t.l')::uuid),
          'in_review:00000000-0000-0000-0000-0000000007a1', '공개 인물 작업본은 in_review, 마지막 편집자 = 만든 사람');
select is((select author_profile_id || ':' || last_editor_profile_id from public.life_events where id = current_setting('t.le')::uuid),
          '00000000-0000-0000-0000-0000000007e1:00000000-0000-0000-0000-0000000007a1', '작성자와 마지막 편집자를 따로 기록');
select pg_temp.add_evidence(current_setting('t.l')::uuid);
select pg_temp.add_evidence(current_setting('t.d')::uuid);
set local role authenticated;

-- ---- 권한 -----------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}', true);
select throws_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$, '42501', null, 'editor는 승인할 수 없다');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}', true);
select throws_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$, '42501', null, 'admin도 reviewer가 아니면 승인할 수 없다');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007f1", "role": "authenticated"}', true);
select throws_ok($$ select public.review_approve('person', '10000000-0000-0000-0000-0000000007b1') $$, '42501', null, 'self는 검토 대상이 아니다');
select throws_ok($$ select public.review_approve('event', '20000000-0000-0000-0000-0000000007b1') $$, '42501', null, 'self 사건도 검토 대상이 아니다');
select throws_ok($$ select public.review_approve('thing', current_setting('t.d')::uuid) $$, '22023', null, '대상 종류는 person·event만');
select throws_ok($$ select public.review_approve('person', gen_random_uuid()) $$, 'P0002', null, '없는 대상');

-- ---- D12: 자기 승인 ---------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007a1", "role": "authenticated"}', true);
select throws_ok($$ select public.review_approve('person', current_setting('t.l')::uuid) $$, '42501', null,
                 'D12: 살아 있는 인물은 마지막 편집자가 승인할 수 없다');
select throws_ok($$ select public.review_approve('event', current_setting('t.le')::uuid) $$, '42501', null,
                 'D12: 살아 있는 인물의 사건은 마지막 편집자가 승인할 수 없다');
select lives_ok($$ select public.review_approve('person', current_setting('t.d')::uuid) $$,
                'D12: 사망한 인물은 자기 승인을 허용한다');
select throws_ok($$ select public.review_approve('event', current_setting('t.ds')::uuid) $$, '42501', null,
                 'D12: 민감 사건은 작성자가 승인할 수 없다 (사망한 인물이어도)');
select lives_ok($$ select public.review_approve('event', current_setting('t.de')::uuid) $$,
                'D12: 사망한 인물의 일반 사건은 자기 승인을 허용한다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}', true);
reset role;
select is((select (detail ->> 'self_approval') || ':' || actor_profile_id from public.audit_log
           where action = 'review_approve' and target_id = current_setting('t.d')::uuid),
          'true:00000000-0000-0000-0000-0000000007a1', '자기 승인은 감사 기록에 self_approval로 남는다');
set local role authenticated;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007f1", "role": "authenticated"}', true);
select lives_ok($$ select public.review_approve('person', current_setting('t.l')::uuid) $$, '다른 reviewer는 살아 있는 인물을 승인한다');
select lives_ok($$ select public.review_approve('event', current_setting('t.le')::uuid) $$, '다른 reviewer는 그 사건을 승인한다');
select lives_ok($$ select public.review_approve('event', current_setting('t.ds')::uuid) $$, '다른 reviewer는 민감 사건을 승인한다');
select throws_ok($$ select public.review_approve('event', current_setting('t.ds')::uuid) $$, '55000', null, '이미 승인된 것은 다시 승인할 수 없다');

select is((select string_agg(title || ':' || age_min || '~' || age_max, ', ' order by age_min)
           from public.person_timeline(current_setting('t.d')::uuid)),
          '허구의 전환점:34.00~35.99, 허구의 민감 사건:40.00~42.00', '승인된 사건이 공개 버전 생년월일 기준 나이로 공개된다');

-- ---- 수정 → 이전 승인본 유지, 반려 → 이전 승인본 유지 -------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}', true);
update public.life_events set title = '허구의 전환점 (수정)' where id = current_setting('t.de')::uuid;
select is((select draft_status from public.life_events where id = current_setting('t.de')::uuid), 'in_review', '승인된 사건을 고치면 in_review');
select is((select count(*)::int from public.person_timeline(current_setting('t.d')::uuid) where title = '허구의 전환점'), 1,
          '고치는 동안 이전 승인본이 계속 공개된다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007f1", "role": "authenticated"}', true);
select throws_ok($$ select public.review_reject('event', current_setting('t.de')::uuid, ' ') $$, '22023', null, '반려 사유는 필수');
select lives_ok($$ select public.review_reject('event', current_setting('t.de')::uuid, '출처 확인 필요') $$, '사유와 함께 반려');
reset role;  -- reviewer는 작업본 테이블을 직접 읽지 않는다 (검토 도구는 B2-3)
select is((select draft_status from public.life_events where id = current_setting('t.de')::uuid), 'rejected', '반려되면 rejected');
set local role authenticated;
select is((select count(*)::int from public.person_timeline(current_setting('t.d')::uuid) where title = '허구의 전환점'), 1,
          '반려해도 이전 승인본은 공개된 채로 남는다');

-- ---- 정정 요청 → 즉시 숨김 → 다시 승인 -------------------------------------------
select lives_ok($$ select public.mark_disputed('event', current_setting('t.ds')::uuid, '정정 요청 접수') $$, '정정 요청 표시');
select is((select count(*)::int from public.person_timeline(current_setting('t.d')::uuid) where title = '허구의 민감 사건'), 0,
          '정정 요청 직후 공개에서 사라진다');
-- 정정 요청은 작성자·참여자·직전 승인자가 아닌 다른 reviewer가 다시 판단한다 (B2-3, ADR-017)
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007d1", "role": "authenticated"}', true);
select lives_ok($$ select public.review_approve('event', current_setting('t.ds')::uuid) $$, '다시 판단해 승인할 수 있다');
select is((select count(*)::int from public.person_timeline(current_setting('t.d')::uuid) where title = '허구의 민감 사건'), 1,
          '다시 승인하면 공개된다');

-- ---- 공개 철회 ----------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007e1", "role": "authenticated"}', true);
select throws_ok($$ select public.unpublish('event', current_setting('t.ds')::uuid) $$, '42501', null, 'editor는 공개 철회를 할 수 없다');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007c1", "role": "authenticated"}', true);
select lives_ok($$ select public.unpublish('person', current_setting('t.l')::uuid, '허구의 철회 사유') $$, 'admin은 공개 인물을 철회할 수 있다');
select is((select count(*)::int from public.public_person('fictional-living')), 0, '철회 직후 공개에서 사라진다');
select throws_ok($$ select public.unpublish('person', '10000000-0000-0000-0000-0000000007b1') $$, '42501', null,
                 'admin도 다른 사용자의 self는 철회할 수 없다');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000007b1", "role": "authenticated"}', true);
select lives_ok($$ select public.unpublish('event', '20000000-0000-0000-0000-0000000007b1') $$, 'self 주인은 자기 사건을 철회할 수 있다');
select is((select count(*)::int from public.person_timeline('10000000-0000-0000-0000-0000000007b1')), 0,
          'self 철회는 visibility를 private으로 바꿔 숨긴다');

reset role;
select * from finish();
rollback;
