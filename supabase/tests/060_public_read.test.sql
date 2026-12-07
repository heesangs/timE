-- 공개 읽기 함수: 공개 조건 6개를 모두 만족할 때만, 고정된 열만 돌려준다. docs/DATABASE.md 3.3·6.3·7.6절, ADR-014.
-- 공개 조건: Person과 사건 각각 visibility = 'public', published_version_id is not null, deleted_at is null.
begin;
select plan(20);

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

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000006a1', 'self@example.test'),
  ('00000000-0000-0000-0000-0000000006e1', 'editor@example.test'),
  ('00000000-0000-0000-0000-0000000006f1', 'reviewer@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-0000000006e1', 'editor'),
  ('00000000-0000-0000-0000-0000000006f1', 'reviewer');

-- editor가 허구 인물 작업본과 사건을 만들고, 다른 사람(reviewer)이 승인한다.
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000006e1", "role": "authenticated"}', true);
set local role authenticated;
select set_config('t.p', public.create_public_person('허구 인물', 'fictional-a', '1879-01-01', 'year', '1955-01-01', 'year')::text, true);
update public.people set visibility = 'public' where id = current_setting('t.p')::uuid;
insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title, summary, visibility)
values (current_setting('t.p')::uuid, 'past', 'turning_point', 'date', '1914-01-01', 'year', '허구의 전환점', '요약', 'public');
select set_config('t.e', (select id::text from public.life_events where title = '허구의 전환점'), true);
reset role;
select pg_temp.add_evidence(current_setting('t.p')::uuid);
set local role authenticated;

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000006f1", "role": "authenticated"}', true);
select public.review_approve('person', current_setting('t.p')::uuid);
select public.review_approve('event', current_setting('t.e')::uuid);
reset role;

-- self: 주인이 공개로 바꾼 self (slug는 아직 정하는 경로가 없어 서버 권한으로 넣는다)
insert into public.people (id, kind, owner_profile_id, display_name, slug, birth_on, birth_precision)
values ('10000000-0000-0000-0000-0000000006a1', 'self', '00000000-0000-0000-0000-0000000006a1', '나', 'self-a', '1990-03-15', 'day');
update public.people set visibility = 'public' where id = '10000000-0000-0000-0000-0000000006a1';

-- ---- anon이 읽는다 -----------------------------------------------------------
set local role anon;
select is((select display_name || ':' || birth_on || ':' || birth_precision || ':' || death_on
           from public.public_person('fictional-a')),
          '허구 인물:1879-01-01:year:1955-01-01', 'anon도 공개 인물을 읽는다 (공개 버전의 생몰일·정확도)');
select is((select title || ':' || age_min || '~' || age_max from public.person_timeline(current_setting('t.p')::uuid)),
          '허구의 전환점:34.00~35.99', 'anon도 공개 사건을 읽는다 (공개 버전 나이)');
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid, 40, 50)),
          0, '나이 구간과 겹치지 않는 사건은 나오지 않는다');

-- self는 이름·정수 나이·(켰을 때만) 출생 연도만
select is((select row(display_name, birth_on, birth_precision, death_on, birth_year)::text
           from public.public_person('self-a')),
          '(나,,,,)', 'self: 생년월일 전체를 내보내지 않고, 출생 연도는 꺼져 있으면 없다');
select is((select current_age from public.public_person('self-a')),
          extract(year from age((now() at time zone 'Asia/Seoul')::date, date '1990-03-15'))::int,
          'self: 나이는 정수');
reset role;
update public.profiles set show_birth_year = true where id = '00000000-0000-0000-0000-0000000006a1';
set local role anon;
select is((select birth_year from public.public_person('self-a')), 1990, 'self: 출생 연도는 사용자가 켰을 때만');
reset role;

select is(
  (select pg_get_function_result('public.public_person(text)'::regprocedure) ~ 'owner|profile'),
  false, 'public_person 반환 열에 소유자 정보가 없다');
select is(
  (select pg_get_function_result('public.person_timeline(uuid, numeric, numeric)'::regprocedure)
          ~ 'owner|author|editor|start_on|end_on|sensitive'),
  false, 'person_timeline 반환 열에 작성자·원본 날짜·민감 표시가 없다');

-- ---- 공개 조건 6개: 하나라도 어긋나면 결과 없음 ----------------------------------
savepoint c;
update public.people set visibility = 'shared' where id = current_setting('t.p')::uuid;
select is((select count(*)::int from public.public_person('fictional-a')), 0, '조건 1 Person visibility: 인물 없음');
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 1 Person visibility: 사건 없음');
rollback to savepoint c;

update public.people set published_version_id = null where id = current_setting('t.p')::uuid;
select is((select count(*)::int from public.public_person('fictional-a')), 0, '조건 2 Person 공개 버전: 인물 없음');
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 2 Person 공개 버전: 사건 없음');
rollback to savepoint c;

update public.people set deleted_at = now() where id = current_setting('t.p')::uuid;
select is((select count(*)::int from public.public_person('fictional-a')), 0, '조건 3 Person 삭제: 인물 없음');
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 3 Person 삭제: 사건 없음');
rollback to savepoint c;

update public.life_events set visibility = 'private' where id = current_setting('t.e')::uuid;
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 4 사건 visibility');
rollback to savepoint c;

update public.life_events set published_version_id = null where id = current_setting('t.e')::uuid;
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 5 사건 공개 버전');
rollback to savepoint c;

update public.life_events set deleted_at = now() where id = current_setting('t.e')::uuid;
select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 0, '조건 6 사건 삭제');
rollback to savepoint c;

select is((select count(*)::int from public.person_timeline(current_setting('t.p')::uuid)), 1, '조건을 되돌리면 다시 보인다');

-- self 사건: 공개 self의 private 사건은 나오지 않고, 공개로 바꾸면 나온다
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title)
values ('20000000-0000-0000-0000-0000000006a1', '10000000-0000-0000-0000-0000000006a1', 'past', 'memory', 'age', 20, '#치열했던');
select is((select count(*)::int from public.person_timeline('10000000-0000-0000-0000-0000000006a1')), 0,
          'self 사건은 기본 private이라 나오지 않는다');
update public.life_events set visibility = 'public' where id = '20000000-0000-0000-0000-0000000006a1';
select is((select title from public.person_timeline('10000000-0000-0000-0000-0000000006a1')), '#치열했던',
          'self 사건을 공개로 바꾸면 나온다');

select * from finish();
rollback;
