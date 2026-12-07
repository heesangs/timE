-- B0-3 (6/6) 서비스 역할 부여·회수. docs/DATABASE.md 6.1·7.3절, ADR-015.
-- admin만, 다른 사람에게만 할 수 있다(자기 역할은 바꿀 수 없다). 모든 변경을 audit_log에 남긴다.
-- 첫 admin은 사람이 DB에서 직접 넣는다(운영 절차). claim_creator는 크리에이터 기능과 함께 만든다.

create function private.check_role_change(p_profile uuid, p_role text)
returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_role('admin');
  if p_profile is null or p_profile = auth.uid() then
    raise exception 'cannot change your own roles' using errcode = '42501';
  end if;
  if p_role is null or p_role not in ('editor', 'reviewer', 'admin') then
    raise exception 'role must be editor, reviewer or admin' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles where id = p_profile and deleted_at is null) then
    raise exception 'profile not found' using errcode = 'P0002';
  end if;
end;
$$;
revoke all on function private.check_role_change(uuid, text) from public;

create function public.admin_grant_role(p_profile uuid, p_role text)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.check_role_change(p_profile, p_role);
  insert into public.profile_roles (profile_id, role, granted_by)
  values (p_profile, p_role, auth.uid())
  on conflict (profile_id, role) do nothing;
  perform private.audit('admin_grant_role', 'profiles', p_profile, jsonb_build_object('role', p_role));
end;
$$;
revoke all on function public.admin_grant_role(uuid, text) from public;
grant execute on function public.admin_grant_role(uuid, text) to authenticated;

create function public.admin_revoke_role(p_profile uuid, p_role text)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.check_role_change(p_profile, p_role);
  delete from public.profile_roles where profile_id = p_profile and role = p_role;
  if not found then
    raise exception 'profile does not have role %', p_role using errcode = 'P0002';
  end if;
  perform private.audit('admin_revoke_role', 'profiles', p_profile, jsonb_build_object('role', p_role));
end;
$$;
revoke all on function public.admin_revoke_role(uuid, text) from public;
grant execute on function public.admin_revoke_role(uuid, text) to authenticated;
