-- 서비스 역할 부여·회수: admin만, 자기 자신에게는 안 된다, 모두 감사 기록. docs/DATABASE.md 6.1·7.3·7.6절, ADR-015.
begin;
select plan(12);

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000009a1', 'admin@example.test'),
  ('00000000-0000-0000-0000-0000000009e1', 'editor@example.test'),
  ('00000000-0000-0000-0000-0000000009b1', 'user@example.test');
insert into public.profile_roles (profile_id, role) values
  ('00000000-0000-0000-0000-0000000009a1', 'admin'),
  ('00000000-0000-0000-0000-0000000009e1', 'editor');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000009e1", "role": "authenticated"}', true);
select throws_ok($$ select public.admin_grant_role('00000000-0000-0000-0000-0000000009e1', 'admin') $$, '42501', null,
                 'editor는 자기 역할을 올릴 수 없다');
select throws_ok($$ select public.admin_grant_role('00000000-0000-0000-0000-0000000009b1', 'editor') $$, '42501', null,
                 'editor는 남에게 역할을 줄 수 없다');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000009a1", "role": "authenticated"}', true);
select throws_ok($$ select public.admin_grant_role('00000000-0000-0000-0000-0000000009a1', 'reviewer') $$, '42501', null,
                 'admin도 자기 자신에게 역할을 줄 수 없다');
select throws_ok($$ select public.admin_revoke_role('00000000-0000-0000-0000-0000000009a1', 'admin') $$, '42501', null,
                 'admin도 자기 역할을 회수할 수 없다');
select throws_ok($$ select public.admin_grant_role('00000000-0000-0000-0000-0000000009b1', 'owner') $$, '22023', null,
                 '정해진 역할만 줄 수 있다');
select throws_ok($$ select public.admin_grant_role(gen_random_uuid(), 'editor') $$, 'P0002', null, '없는 사용자');
select lives_ok($$ select public.admin_grant_role('00000000-0000-0000-0000-0000000009b1', 'reviewer') $$, 'admin은 남에게 역할을 줄 수 있다');
select lives_ok($$ select public.admin_revoke_role('00000000-0000-0000-0000-0000000009e1', 'editor') $$, 'admin은 남의 역할을 회수할 수 있다');
select throws_ok($$ select public.admin_revoke_role('00000000-0000-0000-0000-0000000009e1', 'editor') $$, 'P0002', null,
                 '없는 역할은 회수할 수 없다');

reset role;
select is((select array_agg(role) from public.profile_roles where profile_id = '00000000-0000-0000-0000-0000000009b1'),
          array['reviewer'], '부여한 역할이 생긴다');
select is((select count(*)::int from public.profile_roles where profile_id = '00000000-0000-0000-0000-0000000009e1'),
          0, '회수한 역할이 사라진다');
select is((select array_agg(action || ':' || (detail ->> 'role') || ':' || actor_profile_id order by id) from public.audit_log
           where action like 'admin_%'),
          array['admin_grant_role:reviewer:00000000-0000-0000-0000-0000000009a1',
                'admin_revoke_role:editor:00000000-0000-0000-0000-0000000009a1'],
          '역할 변경은 행위자와 함께 감사 기록에 남는다');

select * from finish();
rollback;
