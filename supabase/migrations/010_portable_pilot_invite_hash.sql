begin;
-- Runtime compatibility follow-up for pilot invite hashing.
-- md5() is built into PostgreSQL/PGlite and avoids extension-schema drift.
-- Existing live invite rows are migrated separately when their original codes are known.

create or replace function public.pilot_invite_available(p_code text,p_email text)
returns boolean language sql security definer set search_path=public as $$
 select exists(select 1 from public.pilot_invites i
 where i.code_hash=md5(lower(trim(coalesce(p_code,''))))
 and i.active and i.used_count<i.max_uses
 and (i.expires_at is null or i.expires_at>clock_timestamp())
 and (i.email is null or lower(i.email)=lower(trim(coalesce(p_email,'')))))
$$;

create or replace function public.admin_create_pilot_invite(p_code text,p_email text default null,p_max_uses integer default 1,p_expires_at timestamptz default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare v uuid;
begin
 if not public.is_admin() then raise exception 'not authorized'; end if;
 if length(trim(coalesce(p_code,'')))<10 then raise exception 'invite code too short'; end if;
 if p_max_uses is null or p_max_uses not between 1 and 1000 then raise exception 'invalid max uses'; end if;
 insert into public.pilot_invites(code_hash,email,max_uses,expires_at,created_by)
 values(md5(lower(trim(p_code))),nullif(lower(trim(coalesce(p_email,''))),''),p_max_uses,p_expires_at,auth.uid())
 returning id into v;
 return v;
end $$;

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
 return new;
end $$;
commit;
