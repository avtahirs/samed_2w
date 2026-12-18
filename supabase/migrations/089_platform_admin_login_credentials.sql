begin;

create table if not exists public.platform_admin_login_credentials(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  secret_hash text not null,
  active boolean not null default true,
  generated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  rotated_at timestamptz not null default now()
);

alter table public.platform_admin_login_credentials enable row level security;
revoke all on public.platform_admin_login_credentials from public,anon,authenticated;

create table if not exists public.platform_admin_access_sessions(
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  session_id text not null,
  entry_mode text not null default 'admin',
  entered_at timestamptz not null default now(),
  unique(user_id,session_id)
);

alter table public.platform_admin_access_sessions enable row level security;
revoke all on public.platform_admin_access_sessions from public,anon,authenticated;

drop policy if exists platform_admin_access_sessions_owner_read on public.platform_admin_access_sessions;
create policy platform_admin_access_sessions_owner_read on public.platform_admin_access_sessions
for select to authenticated using(public.platform_owner());

grant select on public.platform_admin_access_sessions to authenticated;

create or replace function public.owner_set_platform_admin_login_secret(
  p_user uuid,
  p_secret text,
  p_active boolean
) returns void
language plpgsql
security definer
set search_path=public,extensions
as $$
begin
  if not public.platform_owner() then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner login secret is not required'; end if;
  if not exists(
    select 1 from public.platform_admin_members m
    join public.profiles p on p.id=m.user_id and p.is_active
    where m.user_id=p_user and m.active and (m.expires_at is null or m.expires_at>clock_timestamp())
  ) and p_active then
    raise exception 'active delegated admin required';
  end if;

  if p_active then
    if char_length(coalesce(p_secret,''))<16 then raise exception 'admin secret too short'; end if;
    insert into public.platform_admin_login_credentials(user_id,secret_hash,active,generated_by,rotated_at)
    values(p_user,extensions.crypt(p_secret,extensions.gen_salt('bf',10)),true,auth.uid(),clock_timestamp())
    on conflict(user_id) do update set
      secret_hash=excluded.secret_hash,
      active=true,
      generated_by=auth.uid(),
      rotated_at=clock_timestamp();
  else
    update public.platform_admin_login_credentials
    set active=false,rotated_at=clock_timestamp(),generated_by=auth.uid()
    where user_id=p_user;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),
         case when p_active then 'platform_admin_login_secret_rotated' else 'platform_admin_login_secret_revoked' end,
         'profile',p_user,'{}'::jsonb);
end $$;

create or replace function public.verify_platform_admin_login_secret(p_secret text)
returns boolean
language plpgsql
security definer
set search_path=public,extensions
as $$
declare rec public.platform_admin_login_credentials;
begin
  if public.platform_owner() then return true; end if;

  if not exists(
    select 1 from public.platform_admin_members m
    join public.profiles p on p.id=m.user_id and p.is_active
    where m.user_id=auth.uid() and m.active and (m.expires_at is null or m.expires_at>clock_timestamp())
  ) then
    return false;
  end if;

  select * into rec from public.platform_admin_login_credentials where user_id=auth.uid() and active;
  if rec.user_id is null then return false; end if;
  return extensions.crypt(coalesce(p_secret,''),rec.secret_hash)=rec.secret_hash;
end $$;

create or replace function public.record_platform_admin_panel_entry()
returns void
language plpgsql
security definer
set search_path=public
as $$
declare sid text;
declare inserted_count int;
begin
  if not (public.platform_owner() or exists(
    select 1 from public.platform_admin_members m
    join public.profiles p on p.id=m.user_id and p.is_active
    where m.user_id=auth.uid() and m.active and (m.expires_at is null or m.expires_at>clock_timestamp())
  )) then
    raise exception 'management access required';
  end if;

  sid:=coalesce(auth.jwt()->>'session_id',auth.uid()::text||':'||to_char(clock_timestamp(),'YYYYMMDDHH24MI'));

  insert into public.platform_admin_access_sessions(user_id,session_id,entry_mode)
  values(auth.uid(),sid,'admin')
  on conflict(user_id,session_id) do nothing;

  get diagnostics inserted_count = row_count;
  if inserted_count>0 then
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(auth.uid(),'platform_admin_panel_entered','platform_admin',auth.uid(),jsonb_build_object('session_id',sid));
  end if;
end $$;

revoke execute on function public.owner_set_platform_admin_login_secret(uuid,text,boolean) from public,anon,authenticated;
revoke execute on function public.verify_platform_admin_login_secret(text) from public,anon;
revoke execute on function public.record_platform_admin_panel_entry() from public,anon;

grant execute on function public.owner_set_platform_admin_login_secret(uuid,text,boolean) to authenticated;
grant execute on function public.verify_platform_admin_login_secret(text) to authenticated;
grant execute on function public.record_platform_admin_panel_entry() to authenticated;

commit;
