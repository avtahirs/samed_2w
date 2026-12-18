begin;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare r public.user_role;
begin
  r:=case when new.raw_user_meta_data->>'role'='provider'
          then 'provider'::public.user_role
          else 'customer'::public.user_role end;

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

revoke execute on function public.pilot_invite_available(text,text) from anon,authenticated,public;

commit;
