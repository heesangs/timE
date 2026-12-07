-- 가입: profiles 행만 생기고 역할은 없다. 가입 정보로 역할을 지정할 수 없다. docs/DATABASE.md 7.6절.
begin;
select plan(6);

insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data)
values ('00000000-0000-0000-0000-0000000000a1', 'signup@example.test',
        '{"role": "admin", "roles": ["admin", "reviewer"]}', '{"role": "admin"}');

select is(
  (select count(*)::int from public.profiles where id = '00000000-0000-0000-0000-0000000000a1'),
  1, '가입하면 profiles 행이 생긴다'
);
select is(
  (select life_span_pref from public.profiles where id = '00000000-0000-0000-0000-0000000000a1'),
  100::smallint, '기준 수명 기본값 100'
);
select is(
  (select count(*)::int from public.profile_roles where profile_id = '00000000-0000-0000-0000-0000000000a1'),
  0, '메타데이터에 역할을 넣어도 역할이 생기지 않는다'
);

-- 로그인한 사용자로 바꿔 본다
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);

select throws_ok(
  $$ insert into public.profiles (id) values ('00000000-0000-0000-0000-0000000000a2') $$,
  '42501', null, 'authenticated는 profiles를 insert할 수 없다'
);
select throws_ok(
  $$ insert into public.profile_roles (profile_id, role) values ('00000000-0000-0000-0000-0000000000a1', 'admin') $$,
  '42501', null, 'authenticated는 자기 역할을 넣을 수 없다'
);
select is(
  (select array_agg(id) from public.profiles),
  array['00000000-0000-0000-0000-0000000000a1']::uuid[],
  'authenticated는 profiles에서 본인 행만 읽는다 (B0-3)'
);

reset role;
select * from finish();
rollback;
