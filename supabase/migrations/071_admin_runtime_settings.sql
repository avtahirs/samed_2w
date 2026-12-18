begin;

create table if not exists public.platform_runtime_settings(
  id smallint primary key default 1 check(id=1),
  registration_mode text not null default 'open' check(registration_mode in ('open','invite_only','closed')),
  signup_notice text,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id),
  constraint platform_signup_notice_len check(signup_notice is null or char_length(signup_notice)<=1000)
);

insert into public.platform_runtime_settings(id,registration_mode)
values(1,'open')
on conflict(id) do nothing;

alter table public.platform_runtime_settings enable row level security;
revoke all on public.platform_runtime_settings from anon,authenticated;
grant select on public.platform_runtime_settings to authenticated;

drop policy if exists platform_runtime_admin_read on public.platform_runtime_settings;
create policy platform_runtime_admin_read on public.platform_runtime_settings
for select to authenticated using(public.is_admin());

create or replace function public.public_runtime_settings()
returns table(registration_mode text,signup_notice text)
language sql stable security definer
set search_path=public
as $$
  select s.registration_mode,s.signup_notice
  from public.platform_runtime_settings s
  where s.id=1
$$;

create or replace function public.admin_update_runtime_settings(
  p_registration_mode text,
  p_signup_notice text
) returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_registration_mode not in ('open','invite_only','closed')
     or char_length(coalesce(p_signup_notice,''))>1000
  then raise exception 'invalid runtime settings'; end if;

  update public.platform_runtime_settings
  set registration_mode=p_registration_mode,
      signup_notice=nullif(trim(coalesce(p_signup_notice,'')),''),
      updated_at=clock_timestamp(),
      updated_by=auth.uid()
  where id=1;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'runtime_settings_updated','platform_runtime_settings',null,
    jsonb_build_object('registration_mode',p_registration_mode,'signup_notice',nullif(trim(coalesce(p_signup_notice,'')),'')));
end $$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare
  r public.user_role;
  mode_value text;
  invite_code text;
  inv public.pilot_invites;
begin
  select registration_mode into mode_value
  from public.platform_runtime_settings where id=1;

  mode_value:=coalesce(mode_value,'open');

  if mode_value='closed' then
    raise exception 'new registrations are currently closed';
  end if;

  if mode_value='invite_only' then
    invite_code:=trim(coalesce(new.raw_user_meta_data->>'invite_code',''));

    select * into inv
    from public.pilot_invites
    where code_hash=md5(lower(invite_code))
      and active
      and used_count<max_uses
      and (expires_at is null or expires_at>clock_timestamp())
      and (email is null or lower(email)=lower(new.email))
    for update;

    if inv.id is null then
      raise exception 'valid pilot invitation required';
    end if;

    update public.pilot_invites
    set used_count=used_count+1,
        last_used_at=clock_timestamp(),
        active=case when used_count+1>=max_uses then false else active end
    where id=inv.id;
  end if;

  r:=case new.raw_user_meta_data->>'role'
        when 'provider' then 'provider'::public.user_role
        when 'professional' then 'professional'::public.user_role
        else 'customer'::public.user_role
      end;

  insert into public.profiles(id,role,full_name)
  values(new.id,r,left(new.raw_user_meta_data->>'full_name',150));

  insert into public.notification_preferences(user_id)
  values(new.id);

  if coalesce(new.raw_user_meta_data->>'privacy_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'privacy_notice_seen',left(new.raw_user_meta_data->>'privacy_version',100),true,'signup');
  end if;

  if coalesce(new.raw_user_meta_data->>'terms_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'terms_accepted',left(new.raw_user_meta_data->>'terms_version',100),true,'signup');
  end if;

  if r='provider' and coalesce(new.raw_user_meta_data->>'provider_terms_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'provider_terms_accepted',left(new.raw_user_meta_data->>'provider_terms_version',100),true,'signup');
  end if;

  return new;
end $$;

revoke execute on function public.public_runtime_settings() from public;
grant execute on function public.public_runtime_settings() to anon,authenticated;

revoke execute on function public.admin_update_runtime_settings(text,text) from public,anon,authenticated;
grant execute on function public.admin_update_runtime_settings(text,text) to authenticated;

commit;
