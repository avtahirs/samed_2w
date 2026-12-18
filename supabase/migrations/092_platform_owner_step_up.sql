begin;

create table if not exists public.platform_owner_unlocks(
  user_id uuid not null references public.profiles(id) on delete cascade,
  session_id text not null,
  method text not null check(method in ('totp','phone')),
  unlocked_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  primary key(user_id,session_id)
);

alter table public.platform_owner_unlocks enable row level security;
revoke all on public.platform_owner_unlocks from public,anon,authenticated;

create or replace function public.platform_owner_unlock_active()
returns boolean
language sql
stable
security definer
set search_path=public
as $$
  select
    public.platform_owner()
    and coalesce(auth.jwt()->>'aal','')='aal2'
    and exists(
      select 1
      from public.platform_owner_unlocks u
      where u.user_id=auth.uid()
        and u.session_id=coalesce(auth.jwt()->>'session_id','')
        and u.expires_at>clock_timestamp()
    )
$$;

create or replace function public.owner_unlock_current_session(p_method text)
returns timestamptz
language plpgsql
security definer
set search_path=public
as $$
declare
  sid text;
  expiry timestamptz;
begin
  if auth.uid() is null or not public.platform_owner() then
    raise exception 'owner access required';
  end if;
  if coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'mfa aal2 required';
  end if;
  if p_method not in ('totp','phone') then
    raise exception 'invalid owner verification method';
  end if;

  sid:=coalesce(auth.jwt()->>'session_id','');
  if sid='' then raise exception 'session id required'; end if;
  expiry:=clock_timestamp()+interval '15 minutes';

  insert into public.platform_owner_unlocks(user_id,session_id,method,unlocked_at,expires_at)
  values(auth.uid(),sid,p_method,clock_timestamp(),expiry)
  on conflict(user_id,session_id) do update set
    method=excluded.method,
    unlocked_at=clock_timestamp(),
    expires_at=excluded.expires_at;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_owner_unlocked','platform_owner',auth.uid(),
         jsonb_build_object('method',p_method,'expires_at',expiry));

  return expiry;
end $$;

create or replace function public.owner_lock_platform_owner_area()
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  if auth.uid() is null or not public.platform_owner() then
    raise exception 'owner access required';
  end if;

  delete from public.platform_owner_unlocks
  where user_id=auth.uid()
    and session_id=coalesce(auth.jwt()->>'session_id','');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_owner_locked','platform_owner',auth.uid(),'{}'::jsonb);
end $$;

revoke execute on function public.platform_owner_unlock_active() from public,anon;
revoke execute on function public.owner_unlock_current_session(text) from public,anon;
revoke execute on function public.owner_lock_platform_owner_area() from public,anon;
grant execute on function public.platform_owner_unlock_active() to authenticated;
grant execute on function public.owner_unlock_current_session(text) to authenticated;
grant execute on function public.owner_lock_platform_owner_area() to authenticated;

commit;
