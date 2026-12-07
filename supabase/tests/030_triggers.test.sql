-- 트리거: 나이 계산, 검토 상태, self 자동 공개 버전, 생년월일 변경 재계산, 시간 검사.
-- docs/DATABASE.md 3.2·4.5·7.4·8절. 서버(테이블 소유자) 권한으로 실행한다. 클라이언트 경로는 B0-3에서 검사한다.
begin;
select plan(32);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000b1', 'self@example.test');

-- ---- self Person ----------------------------------------------------------
insert into public.people (id, kind, owner_profile_id, birth_on, birth_precision, draft_status, published_version_id)
values ('10000000-0000-0000-0000-000000000001', 'self', '00000000-0000-0000-0000-0000000000b1',
        '1990-03-15', 'day', 'rejected', null);

select is((select draft_status from public.people where id = '10000000-0000-0000-0000-000000000001'),
          'verified', 'self Person은 검토 없이 verified');
select is((select count(*)::int from public.person_versions where person_id = '10000000-0000-0000-0000-000000000001'),
          1, 'self Person을 만들면 공개 버전 1이 생긴다');
select isnt((select published_version_id from public.people where id = '10000000-0000-0000-0000-000000000001'),
            null, 'self Person의 published_version_id가 그 버전을 가리킨다');

-- ---- self 사건: 클라이언트가 보낸 보호 열 값은 덮어쓴다 -------------------------
insert into public.life_events (id, person_id, kind, event_type, anchor, start_age, title,
                                age_min, age_max, draft_status, published_version_id, deleted_at)
values ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001',
        'past', 'memory', 'age', 20.5, '#치열했던', 99, 99, 'rejected',
        '99999999-9999-9999-9999-999999999999', now());

select is((select array[age_min, age_max] from public.life_events where id = '20000000-0000-0000-0000-000000000001'),
          array[20.5, 20.5]::numeric[], '나이 기준 사건: 보낸 age_* 대신 start_age로 계산');
select is((select draft_status from public.life_events where id = '20000000-0000-0000-0000-000000000001'),
          'verified', 'self 사건은 verified (보낸 draft_status 무시)');
select is((select deleted_at from public.life_events where id = '20000000-0000-0000-0000-000000000001'),
          null, '보낸 deleted_at 무시');
select is((select v.version_no from public.life_events e join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000001'),
          1, 'self 사건 저장 → 공개 버전 1 (보낸 published_version_id 무시)');

update public.life_events set title = '#평온했던' where id = '20000000-0000-0000-0000-000000000001';
select is((select v.version_no || ':' || v.title from public.life_events e
           join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000001'),
          '2:#평온했던', 'self 사건을 고치면 새 공개 버전으로 옮긴다');

update public.life_events set visibility = 'public' where id = '20000000-0000-0000-0000-000000000001';
select is((select count(*)::int from public.life_event_versions where event_id = '20000000-0000-0000-0000-000000000001'),
          2, '내용이 아닌 열(visibility)만 바꾸면 새 버전을 만들지 않는다');

-- ---- 시간 검사 --------------------------------------------------------------
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('10000000-0000-0000-0000-000000000001', 'past', 'memory', 'date',
             (now() at time zone 'Asia/Seoul')::date + 30, 'day', '미래') $$,
  '23514', null, '지난 일(날짜 기준)은 미래일 수 없다');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-000000000001', 'past', 'memory', 'age', 90, '미래') $$,
  '23514', null, '지난 일(나이 기준)은 현재 나이를 넘을 수 없다');
select lives_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-000000000001', 'plan', 'wish', 'age', 90, '#여유로운') $$,
  '계획은 현재 나이 뒤여도 된다');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('10000000-0000-0000-0000-000000000001', 'past', 'memory', 'date', '1980-01-01', 'day', '출생 전') $$,
  '23514', null, '출생보다 확실히 앞선 사건은 넣을 수 없다');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_on, start_precision, title)
     values ('10000000-0000-0000-0000-000000000001', 'past', 'memory', 'date', '2010-03-01', 'year', '형식') $$,
  '23514', null, '정확도보다 작은 단위가 내려져 있지 않은 날짜는 거부');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_on, title)
     values ('10000000-0000-0000-0000-000000000001', 'past', 'memory', 'date', '2010-03-01', '정확도 없음') $$,
  '23514', null, '날짜가 있으면 정확도도 있어야 한다');
select throws_ok(
  $$ insert into public.life_events (person_id, kind, event_type, anchor, start_age, title)
     values ('10000000-0000-0000-0000-000000000001', 'plan', 'memory', 'age', 50, '종류') $$,
  '23514', null, 'memory는 past에서만');

-- ---- self 생년월일 변경 → 공개 버전 나이 재계산 -------------------------------
insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
values ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001',
        'past', 'memory', 'date', '2020-03-15', 'day', '#설렜던');
select is((select age_min from public.life_events where id = '20000000-0000-0000-0000-000000000002'),
          30.00, '날짜 기준 self 사건 나이 30');

update public.people set birth_on = '2000-03-15' where id = '10000000-0000-0000-0000-000000000001';
select is((select age_min from public.life_events where id = '20000000-0000-0000-0000-000000000002'),
          20.00, '생년월일을 바꾸면 작업본의 날짜 기준 사건 나이를 다시 계산');
select is((select v.age_min from public.life_events e join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000002'),
          20.00, 'self는 공개 버전 나이도 다시 계산');
select is((select start_age from public.life_events where id = '20000000-0000-0000-0000-000000000001'),
          20.5, '나이 기준 사건은 나이가 원본이라 그대로');
select is((select count(*)::int from public.person_versions where person_id = '10000000-0000-0000-0000-000000000001'),
          2, 'self 생년월일 변경 → Person 공개 버전 2');
select is((select count(*)::int from public.audit_log
           where action = 'recompute_published_ages' and target_id = '10000000-0000-0000-0000-000000000001'),
          1, '재계산 기록이 audit_log에 남는다');

-- ---- 공개 인물: 검토 상태와 공개 버전 유지 -------------------------------------
insert into public.people (id, kind, display_name, birth_on, birth_precision)
values ('10000000-0000-0000-0000-000000000002', 'public_figure', '허구 인물', '1879-01-01', 'year');
select is((select draft_status || ':' || coalesce(published_version_id::text, 'null') from public.people
           where id = '10000000-0000-0000-0000-000000000002'),
          'in_review:null', '공개 인물은 in_review, 공개 버전 없음');

insert into public.life_events (id, person_id, kind, event_type, anchor, start_on, start_precision, title)
values ('20000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000002',
        'past', 'turning_point', 'date', '1914-01-01', 'year', '허구의 전환점');
select is((select array[age_min, age_max] from public.life_events where id = '20000000-0000-0000-0000-000000000003'),
          array[34, 35.99]::numeric[], '연도 정확도 출생·사건 → 34~35.99세');
select is((select draft_status from public.life_events where id = '20000000-0000-0000-0000-000000000003'),
          'in_review', '공개 인물 사건은 in_review');
select is((select count(*)::int from public.life_event_versions where event_id = '20000000-0000-0000-0000-000000000003'),
          0, '공개 인물 사건은 승인 전까지 공개 버전이 없다');

-- 승인을 흉내 낸다 (review_approve는 B0-3)
with pv as (
  insert into public.person_versions (person_id, version_no, display_name, birth_on, birth_precision)
  values ('10000000-0000-0000-0000-000000000002', 1, '허구 인물', '1879-01-01', 'year') returning id)
update public.people set published_version_id = (select id from pv), draft_status = 'verified'
where id = '10000000-0000-0000-0000-000000000002';
with ev as (
  insert into public.life_event_versions (event_id, version_no, kind, event_type, anchor, start_on, start_precision,
                                          title, age_min, age_max)
  values ('20000000-0000-0000-0000-000000000003', 1, 'past', 'turning_point', 'date', '1914-01-01', 'year',
          '허구의 전환점', 34, 35.99) returning id)
update public.life_events set published_version_id = (select id from ev), draft_status = 'verified'
where id = '20000000-0000-0000-0000-000000000003';

update public.life_events set title = '허구의 전환점 (수정)' where id = '20000000-0000-0000-0000-000000000003';
select is((select e.draft_status || ':' || v.title from public.life_events e
           join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000003'),
          'in_review:허구의 전환점', '승인된 사건을 고치면 in_review, 이전 승인본이 계속 공개');

update public.people set birth_on = '1870-01-01', birth_precision = 'decade'
where id = '10000000-0000-0000-0000-000000000002';
select is((select draft_status from public.people where id = '10000000-0000-0000-0000-000000000002'),
          'in_review', '공개 인물의 생년월일을 고치면 in_review');
select is((select array[age_min, age_max] from public.life_events where id = '20000000-0000-0000-0000-000000000003'),
          array[34, 44.99]::numeric[], '작업본 사건 나이는 새 생년월일로 다시 계산');
select is((select v.age_max from public.life_events e join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000003'),
          35.99, '공개 버전 나이는 공개된 생년월일 기준이라 승인 전까지 그대로');

-- 새 생년월일이 승인되었다고 보고 재계산한다
with pv as (
  insert into public.person_versions (person_id, version_no, display_name, birth_on, birth_precision)
  values ('10000000-0000-0000-0000-000000000002', 2, '허구 인물', '1870-01-01', 'decade') returning id)
update public.people set published_version_id = (select id from pv)
where id = '10000000-0000-0000-0000-000000000002';
select is(private.recompute_published_ages('10000000-0000-0000-0000-000000000002'), 1,
          'recompute_published_ages: 바뀐 공개 버전 1개');
select is((select v.age_max || ':' || v.title from public.life_events e
           join public.life_event_versions v on v.id = e.published_version_id
           where e.id = '20000000-0000-0000-0000-000000000003'),
          '44.99:허구의 전환점', '공개 버전의 나이만 바뀌고 내용은 그대로');

select * from finish();
rollback;
