begin;
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
declare r public.user_role; inv public.pilot_invites; invite_code text;
begin
 invite_code:=trim(coalesce(new.raw_user_meta_data->>'invite_code',''));
 select * into inv from public.pilot_invites
 where code_hash=md5(lower(invite_code))
 and active and used_count<max_uses
 and (expires_at is null or expires_at>clock_timestamp())
 and (email is null or lower(email)=lower(new.email))
 for update;
 if inv.id is null then raise exception 'valid pilot invitation required'; end if;
 update public.pilot_invites set used_count=used_count+1,last_used_at=clock_timestamp(),
 active=case when used_count+1>=max_uses then false else active end where id=inv.id;
 r:=case when new.raw_user_meta_data->>'role'='provider' then 'provider'::public.user_role else 'customer'::public.user_role end;
 insert into public.profiles(id,role,full_name) values(new.id,r,left(new.raw_user_meta_data->>'full_name',150));
 insert into public.notification_preferences(user_id) values(new.id);
 if coalesce(new.raw_user_meta_data->>'privacy_version','')<>'' then insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'privacy_notice_seen',left(new.raw_user_meta_data->>'privacy_version',100),true,'signup'); end if;
 if coalesce(new.raw_user_meta_data->>'terms_version','')<>'' then insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'terms_accepted',left(new.raw_user_meta_data->>'terms_version',100),true,'signup'); end if;
 if r='provider' and coalesce(new.raw_user_meta_data->>'provider_terms_version','')<>'' then insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'provider_terms_accepted',left(new.raw_user_meta_data->>'provider_terms_version',100),true,'signup'); end if;
 update auth.users set raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb)-'invite_code' where id=new.id;
 return new;
end $$;
commit;
