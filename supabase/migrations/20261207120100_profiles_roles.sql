-- B0-2 (2/6) 계정과 서비스 역할. docs/DATABASE.md 2·5·6절, ADR-015.
-- profiles에는 역할 열이 없다. 역할은 profile_roles에만 있고, 가입 때 정할 수 없다.

create table public.profiles (
  id              uuid primary key references auth.users (id) on delete cascade,
  display_name    text check (display_name is null or char_length(display_name) between 1 and 40),
  life_span_pref  smallint not null default 100 check (life_span_pref in (80, 100)),
  show_birth_year boolean  not null default false,
  created_at      timestamptz not null default now(),
  deleted_at      timestamptz
);
alter table public.profiles enable row level security;

create table public.profile_roles (
  profile_id uuid not null references public.profiles (id) on delete cascade,
  role       text not null constraint profile_roles_value check (role in ('editor', 'reviewer', 'admin')),
  granted_by uuid references public.profiles (id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (profile_id, role)
);
alter table public.profile_roles enable row level security;

-- 로그인한 사용자의 서비스 역할 확인. 특권 함수와 RLS 정책이 쓴다 (6.1절).
create function private.has_role(p_profile uuid, p_role text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profile_roles r
    where r.profile_id = p_profile and r.role = p_role
  );
$$;
revoke all on function private.has_role(uuid, text) from public;

-- 가입하면 profiles 행만 만든다. 가입 정보(raw_user_meta_data 등)의 어떤 값도 역할로 읽지 않는다.
create function private.on_auth_user_created()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id) values (new.id);
  return new;
end;
$$;
revoke all on function private.on_auth_user_created() from public;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.on_auth_user_created();
