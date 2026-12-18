-- Controlled pilot access and richer company/device/request data.
begin;

alter table public.profiles add column if not exists job_title text;
alter table public.companies add column if not exists sector text, add column if not exists website text;
alter table public.devices add column if not exists site_location text;
alter table public.repair_requests add column if not exists pickup_address text, add column if not exists desired_turnaround_hours integer;

alter table public.profiles drop constraint if exists profiles_job_title_len;
alter table public.profiles add constraint profiles_job_title_len check(job_title is null or char_length(job_title)<=120);
alter table public.companies drop constraint if exists companies_sector_len;
alter table public.companies add constraint companies_sector_len check(sector is null or char_length(sector)<=160);
alter table public.companies drop constraint if exists companies_website_len;
alter table public.companies add constraint companies_website_len check(website is null or char_length(website)<=300);
alter table public.devices drop constraint if exists devices_site_location_len;
alter table public.devices add constraint devices_site_location_len check(site_location is null or char_length(site_location)<=200);
alter table public.repair_requests drop constraint if exists repair_requests_pickup_address_len;
alter table public.repair_requests add constraint repair_requests_pickup_address_len check(pickup_address is null or char_length(pickup_address)<=700);
alter table public.repair_requests drop constraint if exists repair_requests_desired_hours_range;
alter table public.repair_requests add constraint repair_requests_desired_hours_range check(desired_turnaround_hours is null or desired_turnaround_hours between 1 and 87600);

create table if not exists public.pilot_invites(
 id uuid primary key default gen_random_uuid(),
 code_hash text not null unique,
 email text,
 active boolean not null default true,
 max_uses integer not null default 1 check(max_uses between 1 and 1000),
 used_count integer not null default 0 check(used_count>=0),
 expires_at timestamptz,
 created_by uuid references public.profiles(id),
 created_at timestamptz not null default now(),
 last_used_at timestamptz
);
alter table public.pilot_invites enable row level security;
revoke all on public.pilot_invites from public,anon,authenticated;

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

create or replace function public.create_company_profile_for_current_user(p_name text,p_city text,p_sector text,p_website text,p_tax text,p_address text,p_job_title text,p_phone text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_company uuid; v_role public.user_role;
begin
 select role into v_role from public.profiles where id=auth.uid() and is_active for update;
 if v_role is null or v_role='admin' then raise exception 'not authorized'; end if;
 if exists(select 1 from public.company_members where user_id=auth.uid()) then raise exception 'membership already exists'; end if;
 if p_name is null or length(trim(p_name)) not between 2 and 200 or p_city is null or length(trim(p_city)) not between 2 and 100
 or length(coalesce(p_sector,''))>160 or length(coalesce(p_website,''))>300 or length(coalesce(p_tax,''))>30
 or length(coalesce(p_address,''))>500 or length(coalesce(p_job_title,''))>120 or length(coalesce(p_phone,''))>40 then raise exception 'invalid company data'; end if;
 insert into public.companies(name,city,sector,website,tax_number,address)
 values(trim(p_name),trim(p_city),nullif(trim(p_sector),''),nullif(trim(p_website),''),nullif(trim(p_tax),''),nullif(trim(p_address),'')) returning id into v_company;
 insert into public.company_members(company_id,user_id,member_role) values(v_company,auth.uid(),case when v_role='provider' then 'provider_admin' else 'company_admin' end);
 update public.profiles set job_title=nullif(trim(p_job_title),''),phone=nullif(trim(p_phone),'') where id=auth.uid();
 if v_role='provider' then insert into public.service_providers(company_id,public_name) values(v_company,trim(p_name)); end if;
 return v_company;
end $$;

create or replace function public.update_account_settings_v2(p_full_name text,p_phone text,p_job_title text,p_name text,p_city text,p_sector text,p_website text,p_tax text,p_address text)
returns void language plpgsql security definer set search_path=public as $$
declare c uuid;
begin
 if not public.is_active_user() then raise exception 'not authorized'; end if;
 if p_full_name is null or length(trim(p_full_name)) not between 2 and 150 or length(coalesce(p_phone,''))>40 or length(coalesce(p_job_title,''))>120 then raise exception 'invalid profile'; end if;
 select company_id into c from public.company_members where user_id=auth.uid() and member_role in ('company_admin','provider_admin');
 if c is not null then
  if not public.is_company_member(c) or p_name is null or length(trim(p_name)) not between 2 and 200 or p_city is null or length(trim(p_city)) not between 2 and 100
  or length(coalesce(p_sector,''))>160 or length(coalesce(p_website,''))>300 or length(coalesce(p_tax,''))>30 or length(coalesce(p_address,''))>500 then raise exception 'invalid company data'; end if;
  update public.companies set name=trim(p_name),city=trim(p_city),sector=nullif(trim(p_sector),''),website=nullif(trim(p_website),''),tax_number=nullif(trim(p_tax),''),address=nullif(trim(p_address),'') where id=c;
  update public.service_providers set public_name=trim(p_name) where company_id=c;
 end if;
 update public.profiles set full_name=trim(p_full_name),phone=nullif(trim(p_phone),''),job_title=nullif(trim(p_job_title),'') where id=auth.uid();
end $$;

create or replace function public.create_device_for_current_user(p_brand text,p_model text,p_serial text,p_category text,p_site_location text,p_notes text)
returns uuid language plpgsql security definer set search_path=public as $$
declare c uuid; d uuid;
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active) then raise exception 'not authorized'; end if;
 select company_id into c from public.company_members where user_id=auth.uid();
 if c is null then raise exception 'company required'; end if;
 if p_brand is null or length(trim(p_brand)) not between 1 and 100 or p_model is null or length(trim(p_model)) not between 1 and 150
 or p_category is null or p_category not in ('Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other')
 or length(coalesce(p_serial,''))>150 or length(coalesce(p_site_location,''))>200 or length(coalesce(p_notes,''))>2000 then raise exception 'invalid device'; end if;
 insert into public.devices(company_id,brand,model,serial_number,category,site_location,notes)
 values(c,trim(p_brand),trim(p_model),nullif(trim(p_serial),''),p_category,nullif(trim(p_site_location),''),nullif(trim(p_notes),'')) returning id into d;
 return d;
end $$;

create or replace function public.update_device_for_current_user(p_device uuid,p_brand text,p_model text,p_serial text,p_category text,p_site_location text,p_notes text)
returns void language plpgsql security definer set search_path=public as $$
declare c uuid;
begin
 select company_id into c from public.devices where id=p_device for update;
 if c is null or not public.is_company_member(c) then raise exception 'not authorized'; end if;
 if p_brand is null or length(trim(p_brand)) not between 1 and 100 or p_model is null or length(trim(p_model)) not between 1 and 150
 or p_category is null or p_category not in ('Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other')
 or length(coalesce(p_serial,''))>150 or length(coalesce(p_site_location,''))>200 or length(coalesce(p_notes,''))>2000 then raise exception 'invalid device'; end if;
 update public.devices set brand=trim(p_brand),model=trim(p_model),serial_number=nullif(trim(p_serial),''),category=p_category,
 site_location=nullif(trim(p_site_location),''),notes=nullif(trim(p_notes),'') where id=p_device;
end $$;

create or replace function public.create_repair_request_v2(p_device uuid,p_brand text,p_model text,p_serial text,p_category text,p_error text,p_description text,p_urgency public.urgency_level,p_city text,p_loss numeric,p_pickup_address text,p_desired_hours integer)
returns uuid language plpgsql security definer set search_path=public as $$
declare c uuid; d uuid; r uuid;
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active) then raise exception 'not authorized'; end if;
 select company_id into c from public.company_members where user_id=auth.uid();
 if c is null or not public.is_company_member(c) then raise exception 'company required'; end if;
 if p_device is not null then
  select id into d from public.devices where id=p_device and company_id=c;
  if d is null then raise exception 'device not available'; end if;
 else
  if p_brand is null or length(trim(p_brand)) not between 1 and 100 or p_model is null or length(trim(p_model)) not between 1 and 150
  or p_category is null or p_category not in ('Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other') or length(coalesce(p_serial,''))>150 then raise exception 'invalid device'; end if;
  insert into public.devices(company_id,brand,model,serial_number,category) values(c,trim(p_brand),trim(p_model),nullif(trim(p_serial),''),p_category) returning id into d;
 end if;
 if p_description is null or length(trim(p_description)) not between 5 and 8000 or p_city is null or length(trim(p_city)) not between 2 and 100 or p_urgency is null
 or length(coalesce(p_error,''))>100 or (p_loss is not null and (p_loss<0 or p_loss>=1000000000000))
 or length(coalesce(p_pickup_address,''))>700 or (p_desired_hours is not null and p_desired_hours not between 1 and 87600) then raise exception 'invalid request'; end if;
 insert into public.repair_requests(company_id,device_id,created_by,urgency,error_code,description,production_loss_per_hour,city,pickup_address,desired_turnaround_hours)
 values(c,d,auth.uid(),p_urgency,nullif(trim(p_error),''),trim(p_description),p_loss,trim(p_city),nullif(trim(p_pickup_address),''),p_desired_hours) returning id into r;
 perform public.match_request_to_providers(r);
 return r;
end $$;

revoke execute on function public.pilot_invite_available(text,text) from public,authenticated;
grant execute on function public.pilot_invite_available(text,text) to anon;
revoke execute on function public.admin_create_pilot_invite(text,text,integer,timestamptz) from public,anon;
grant execute on function public.admin_create_pilot_invite(text,text,integer,timestamptz) to authenticated;
revoke execute on function public.create_company_profile_for_current_user(text,text,text,text,text,text,text,text) from public,anon;
grant execute on function public.create_company_profile_for_current_user(text,text,text,text,text,text,text,text) to authenticated;
revoke execute on function public.update_account_settings_v2(text,text,text,text,text,text,text,text,text) from public,anon;
grant execute on function public.update_account_settings_v2(text,text,text,text,text,text,text,text,text) to authenticated;
revoke execute on function public.create_device_for_current_user(text,text,text,text,text,text) from public,anon;
grant execute on function public.create_device_for_current_user(text,text,text,text,text,text) to authenticated;
revoke execute on function public.update_device_for_current_user(uuid,text,text,text,text,text,text) from public,anon;
grant execute on function public.update_device_for_current_user(uuid,text,text,text,text,text,text) to authenticated;
revoke execute on function public.create_repair_request_v2(uuid,text,text,text,text,text,text,public.urgency_level,text,numeric,text,integer) from public,anon;
grant execute on function public.create_repair_request_v2(uuid,text,text,text,text,text,text,public.urgency_level,text,numeric,text,integer) to authenticated;
create index if not exists idx_pilot_invites_email on public.pilot_invites(lower(email)) where email is not null;

commit;
