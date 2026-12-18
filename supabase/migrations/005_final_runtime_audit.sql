-- v1.5: apply AFTER 001..004. Transactional upgrade; no historical migrations edited.
begin;
revoke create on schema public from public,anon,authenticated;

-- Every API request, including an existing JWT, is checked against the live profile.
create or replace function public.is_active_user() returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and is_active)
$$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active)
 and coalesce(auth.jwt()->>'aal','')='aal2'
$$;
create or replace function public.is_company_member(p_company uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.company_members m
 join public.profiles p on p.id=m.user_id join public.companies c on c.id=m.company_id
 where m.company_id=p_company and m.user_id=auth.uid() and p.is_active and c.is_active)
$$;
create or replace function public.provider_id_for_user() returns uuid
language sql stable security definer set search_path=public as $$
 select sp.id from public.service_providers sp
 join public.company_members cm on cm.company_id=sp.company_id
 join public.profiles p on p.id=cm.user_id join public.companies c on c.id=cm.company_id
 where cm.user_id=auth.uid() and p.role='provider' and p.is_active and c.is_active
 order by sp.id limit 1
$$;
create function public.provider_is_eligible(p_provider uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.service_providers sp join public.companies c on c.id=sp.company_id
 where sp.id=p_provider and sp.verification_status='verified' and c.is_active
 and exists(select 1 from public.provider_documents d where d.provider_id=sp.id and d.status='approved' and (d.expires_on is null or d.expires_on>=current_date))
 and exists(select 1 from public.company_members cm join public.profiles p on p.id=cm.user_id where cm.company_id=c.id and p.role='provider' and p.is_active))
$$;
create or replace function public.owns_request(p_request uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.repair_requests r join public.profiles p on p.id=auth.uid()
 where r.id=p_request and p.role='customer' and public.is_company_member(r.company_id))
$$;
create or replace function public.operates_request(p_request uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.repair_requests r join public.service_providers sp on sp.id=r.accepted_provider_id
 where r.id=p_request and sp.id=public.provider_id_for_user() and sp.verification_status='verified')
$$;
create or replace function public.can_view_request(p_request uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select public.is_active_user() and (public.is_admin() or public.owns_request(p_request)
 or public.operates_request(p_request) or exists(
 select 1 from public.request_matches rm join public.repair_requests r on r.id=rm.request_id
 join public.service_providers sp on sp.id=rm.provider_id
 where rm.request_id=p_request and rm.provider_id=public.provider_id_for_user()
 and public.provider_is_eligible(sp.id) and r.status in ('open','quotes_received')
 and rm.status in ('invited','viewed','quoted')))
$$;
create or replace function public.can_message_request(p_request uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select public.is_active_user() and (public.is_admin() or public.owns_request(p_request) or public.operates_request(p_request))
$$;
create or replace function public.storage_parent(p_name text) returns uuid
language plpgsql immutable set search_path=public as $$
declare v text;
begin
 v:=split_part(p_name,'/',1);
 if v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 or split_part(p_name,'/',2)='' or p_name like '%/../%' then return null; end if;
 return v::uuid;
end $$;

-- One-company MVP: unique user membership also serializes concurrent onboarding.
create unique index if not exists company_members_one_company on public.company_members(user_id);
create unique index if not exists transactions_one_per_request on public.transactions(request_id);
create unique index if not exists request_media_unique_path on public.request_media(storage_path);
create unique index if not exists provider_docs_unique_path on public.provider_documents(storage_path);
create unique index if not exists one_accepted_quote on public.quotes(request_id) where status='accepted';
alter table public.test_reports add column report_sequence bigserial;
alter table public.test_reports add column work_revision integer not null default 0;
alter table public.repair_jobs add column work_revision integer not null default 0;
alter table public.repair_jobs add column conditional_test_approved_id uuid references public.test_reports(id);
alter table public.repair_jobs add column conditional_test_approved_at timestamptz;
alter table public.support_cases add column warranty_id uuid references public.warranties(id);
alter table public.repair_jobs add constraint final_price_positive check(final_price is null or (final_price>0 and final_price<1000000000000));
alter table public.test_reports add constraint test_duration_range check(test_duration_minutes between 0 and 100000);
alter table public.warranties add constraint warranty_dates_valid check(ends_on>=starts_on);
alter table public.transactions add constraint transaction_amounts_valid check(
 gross_amount>=0 and gross_amount<1000000000000 and platform_fee>=0 and platform_fee<=gross_amount
 and provider_payout=gross_amount-platform_fee);
create table public.ai_scan_limits(user_id uuid primary key references public.profiles(id),window_start timestamptz not null,used integer not null);
alter table public.ai_scan_limits enable row level security;

-- Replace all old policies to eliminate permissive OR combinations and ambiguous correlated columns.
do $$ declare p record; begin
 for p in select tablename,policyname from pg_policies where schemaname='public' loop
 execute format('drop policy %I on public.%I',p.policyname,p.tablename);
 end loop;
end $$;

create policy profiles_read on public.profiles for select to authenticated using(id=auth.uid() or public.is_admin());
create policy profiles_update on public.profiles for update to authenticated using(id=auth.uid() and public.is_active_user()) with check(id=auth.uid());
create policy companies_read on public.companies for select to authenticated using(public.is_company_member(id) or public.is_admin());
create policy companies_update on public.companies for update to authenticated using(public.is_company_member(id) and exists(
 select 1 from public.company_members cm where cm.company_id=companies.id and cm.user_id=auth.uid() and cm.member_role in ('company_admin','provider_admin')));
create policy members_read on public.company_members for select to authenticated using(public.is_company_member(company_id) or public.is_admin());
create policy providers_read on public.service_providers for select to authenticated using(public.is_active_user() and (
 verification_status='verified' or public.is_company_member(company_id) or public.is_admin()));
create policy providers_update on public.service_providers for update to authenticated using(id=public.provider_id_for_user()) with check(id=public.provider_id_for_user());
create policy docs_read on public.provider_documents for select to authenticated using(public.is_active_user() and (provider_id=public.provider_id_for_user() or public.is_admin()));
create policy docs_insert on public.provider_documents for insert to authenticated with check(
 provider_id=public.provider_id_for_user() and status='pending'
 and public.storage_parent(storage_path)=provider_id
 and exists(select 1 from storage.objects o where o.bucket_id='provider-docs' and o.name=provider_documents.storage_path and o.owner_id=auth.uid()::text));
create policy devices_read on public.devices for select to authenticated using(public.is_company_member(company_id) or public.is_admin()
 or exists(select 1 from public.repair_requests r where r.device_id=devices.id and public.can_view_request(r.id)));
create policy requests_read on public.repair_requests for select to authenticated using(public.can_view_request(id));
create policy media_read on public.request_media for select to authenticated using(public.can_view_request(request_id));
create policy media_insert on public.request_media for insert to authenticated with check(
 uploaded_by=auth.uid() and public.can_message_request(request_id)
 and public.storage_parent(storage_path)=request_id
 and exists(select 1 from storage.objects o where o.bucket_id='request-media' and o.name=request_media.storage_path and o.owner_id=auth.uid()::text));
create policy matches_read on public.request_matches for select to authenticated using(public.is_active_user() and (
 public.is_admin() or public.owns_request(request_id) or provider_id=public.provider_id_for_user()));
create policy quotes_read on public.quotes for select to authenticated using(public.is_active_user() and (
 public.is_admin() or public.owns_request(request_id) or provider_id=public.provider_id_for_user()));
create policy jobs_read on public.repair_jobs for select to authenticated using(public.can_message_request(request_id));
create policy reports_read on public.test_reports for select to authenticated using(exists(
 select 1 from public.repair_jobs j where j.id=test_reports.job_id and public.can_message_request(j.request_id)));
create policy warranties_read on public.warranties for select to authenticated using(exists(
 select 1 from public.repair_jobs j where j.id=warranties.job_id and public.can_message_request(j.request_id)));
create policy messages_read on public.messages for select to authenticated using(public.can_message_request(request_id));
create policy messages_insert on public.messages for insert to authenticated with check(sender_id=auth.uid() and public.can_message_request(request_id));
create policy notifications_read on public.notifications for select to authenticated using(public.is_active_user() and user_id=auth.uid());
create policy notifications_update on public.notifications for update to authenticated using(public.is_active_user() and user_id=auth.uid()) with check(user_id=auth.uid());
create policy cases_read on public.support_cases for select to authenticated using(public.can_message_request(request_id));
create policy cases_insert on public.support_cases for insert to authenticated with check(opened_by=auth.uid() and public.can_message_request(request_id)
 and status='open' and warranty_id is null and char_length(trim(subject)) between 3 and 200 and char_length(trim(description)) between 10 and 8000);
create policy transactions_read on public.transactions for select to authenticated using(public.is_active_user() and (
 public.is_admin() or public.owns_request(request_id) or public.operates_request(request_id)));
create policy audit_read on public.audit_logs for select to authenticated using(public.is_admin());
create policy consents_read on public.legal_consents for select to authenticated using(public.is_active_user() and (user_id=auth.uid() or public.is_admin()));
create policy history_read on public.job_status_history for select to authenticated using(public.can_message_request(request_id));
create policy prefs_read on public.notification_preferences for select to authenticated using(public.is_active_user() and user_id=auth.uid());
create policy prefs_update on public.notification_preferences for update to authenticated using(public.is_active_user() and user_id=auth.uid()) with check(user_id=auth.uid() and in_app);
create policy integration_read on public.integration_events for select to authenticated using(public.is_admin());
create policy verification_read on public.provider_verification_events for select to authenticated using(public.is_admin());
create policy ratings_read on public.provider_ratings for select to authenticated using(public.is_active_user() and (
 public.is_admin() or public.owns_request(request_id) or provider_id=public.provider_id_for_user()));
create policy ratings_insert on public.provider_ratings for insert to authenticated with check(created_by=auth.uid() and public.owns_request(request_id)
 and exists(select 1 from public.repair_requests r where r.id=provider_ratings.request_id and r.status='completed' and r.accepted_provider_id=provider_ratings.provider_id));

-- Explicit ACLs work on Supabase installations with or without legacy default grants.
revoke all on all tables in schema public from anon,authenticated;
revoke all on all sequences in schema public from anon,authenticated;
grant usage on schema public to authenticated;
grant select on public.profiles,public.companies,public.company_members,public.service_providers,public.provider_documents,
 public.devices,public.repair_requests,public.request_media,public.request_matches,public.quotes,public.repair_jobs,
 public.test_reports,public.warranties,public.messages,public.notifications,public.support_cases,public.transactions,
 public.audit_logs,public.legal_consents,public.job_status_history,public.notification_preferences,
 public.integration_events,public.provider_verification_events,public.provider_ratings to authenticated;
grant update(full_name,phone) on public.profiles to authenticated;
grant update(name,city,tax_number,address) on public.companies to authenticated;
grant update(brands,device_categories,cities,express_service,onsite_service,warranty_months) on public.service_providers to authenticated;
grant update(read_at) on public.notifications to authenticated;
grant insert(provider_id,doc_type,storage_path) on public.provider_documents to authenticated;
grant insert(request_id,uploaded_by,storage_path,media_type) on public.request_media to authenticated;
grant insert(request_id,sender_id,body) on public.messages to authenticated;
grant insert(request_id,opened_by,subject,description) on public.support_cases to authenticated;
grant insert(request_id,provider_id,created_by,score,comment) on public.provider_ratings to authenticated;

-- Metadata is untrusted: a public signup can NEVER create an administrator.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path=public as $$
declare r public.user_role;
begin
 r:=case when new.raw_user_meta_data->>'role'='provider' then 'provider'::public.user_role else 'customer'::public.user_role end;
 insert into public.profiles(id,role,full_name) values(new.id,r,left(new.raw_user_meta_data->>'full_name',150));
 insert into public.notification_preferences(user_id) values(new.id);
 if coalesce(new.raw_user_meta_data->>'privacy_version','')<>'' then
 insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'privacy_notice_seen',left(new.raw_user_meta_data->>'privacy_version',100),true,'signup'); end if;
 if coalesce(new.raw_user_meta_data->>'terms_version','')<>'' then
 insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'terms_accepted',left(new.raw_user_meta_data->>'terms_version',100),true,'signup'); end if;
 if r='provider' and coalesce(new.raw_user_meta_data->>'provider_terms_version','')<>'' then
 insert into public.legal_consents(user_id,consent_type,version,granted,source) values(new.id,'provider_terms_accepted',left(new.raw_user_meta_data->>'provider_terms_version',100),true,'signup'); end if;
 return new;
end $$;

create or replace function public.create_company_for_current_user(p_name text,p_city text) returns uuid
language plpgsql security definer set search_path=public as $$
declare v_company uuid; v_role public.user_role;
begin
 select role into v_role from public.profiles where id=auth.uid() and is_active for update;
 if v_role is null or v_role='admin' then raise exception 'not authorized'; end if;
 if exists(select 1 from public.company_members where user_id=auth.uid()) then raise exception 'membership already exists'; end if;
 if p_name is null or p_city is null or length(trim(p_name)) not between 2 and 200 or length(trim(p_city)) not between 2 and 100 then raise exception 'invalid company data'; end if;
 insert into public.companies(name,city) values(trim(p_name),trim(p_city)) returning id into v_company;
 insert into public.company_members(company_id,user_id,member_role) values(v_company,auth.uid(),case when v_role='provider' then 'provider_admin' else 'company_admin' end);
 if v_role='provider' then insert into public.service_providers(company_id,public_name) values(v_company,trim(p_name)); end if;
 return v_company;
end $$;

create or replace function public.match_request_to_providers(p_request_id uuid) returns integer
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; d public.devices; n integer;
begin
 select * into r from public.repair_requests where id=p_request_id for update;
 if r.id is null or not (public.owns_request(p_request_id) or public.is_admin()) then raise exception 'not authorized'; end if;
 if r.status not in ('open','quotes_received') then raise exception 'request is closed for matching'; end if;
 select * into d from public.devices where id=r.device_id;
 insert into public.request_matches(request_id,provider_id,match_score,reason)
 select r.id,sp.id,least(100,35*(case when d.brand=any(sp.brands) then 1 else 0 end)
 +35*(case when d.category=any(sp.device_categories) then 1 else 0 end)
 +case when r.city=any(sp.cities) then 15 else 5 end
 +case when r.urgency='production_stopped' and sp.express_service then 10 else 0 end+coalesce(sp.platform_score,50)/10),
 jsonb_build_object('brand',d.brand,'category',d.category,'city',r.city,'urgent',r.urgency)
 from public.service_providers sp join public.companies c on c.id=sp.company_id
 where public.provider_is_eligible(sp.id) and c.is_active
 and not exists(select 1 from public.request_matches old_match where old_match.request_id=r.id and old_match.provider_id=sp.id)
 and exists(select 1 from public.company_members cm join public.profiles p on p.id=cm.user_id where cm.company_id=c.id and p.role='provider' and p.is_active)
 and (cardinality(sp.brands)=0 or d.brand=any(sp.brands))
 and (cardinality(sp.device_categories)=0 or d.category=any(sp.device_categories))
 order by 3 desc,sp.id limit 5 on conflict(request_id,provider_id) do nothing;
 get diagnostics n=row_count; return n;
end $$;

-- Device + request + matching are committed together, with no orphan device on failure.
create function public.create_repair_request(p_brand text,p_model text,p_serial text,p_category text,p_error text,
 p_description text,p_urgency public.urgency_level,p_city text,p_loss numeric) returns uuid
language plpgsql security definer set search_path=public as $$
declare c uuid; d uuid; r uuid;
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active) then raise exception 'not authorized'; end if;
 select company_id into c from public.company_members where user_id=auth.uid();
 if c is null or not public.is_company_member(c) then raise exception 'company required'; end if;
 if p_brand is null or length(trim(p_brand)) not between 1 and 100 or p_model is null or length(trim(p_model)) not between 1 and 150
 or p_category is null or p_category not in ('Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other')
 or p_description is null or length(trim(p_description)) not between 5 and 8000
 or p_city is null or length(trim(p_city)) not between 2 and 100 or p_urgency is null
 or length(coalesce(p_serial,''))>150 or length(coalesce(p_error,''))>100
 or (p_loss is not null and (p_loss<0 or p_loss>=1000000000000)) then raise exception 'invalid request'; end if;
 insert into public.devices(company_id,brand,model,serial_number,category) values(c,trim(p_brand),trim(p_model),nullif(trim(p_serial),''),p_category) returning id into d;
 insert into public.repair_requests(company_id,device_id,created_by,urgency,error_code,description,production_loss_per_hour,city)
 values(c,d,auth.uid(),p_urgency,nullif(trim(p_error),''),trim(p_description),p_loss,trim(p_city)) returning id into r;
 perform public.match_request_to_providers(r); return r;
end $$;

create function public.submit_quote(p_request uuid,p_min numeric,p_max numeric,p_hours integer,p_warranty integer,p_notes text) returns uuid
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; p uuid; q public.quotes; v uuid;
begin
 p:=public.provider_id_for_user();
 if p is null or not public.provider_is_eligible(p) then raise exception 'verified provider required'; end if;
 select * into r from public.repair_requests where id=p_request for update;
 if r.id is null or r.status not in ('open','quotes_received') then raise exception 'request is closed for quoting'; end if;
 if not exists(select 1 from public.request_matches where request_id=p_request and provider_id=p and status in ('invited','viewed','quoted')) then raise exception 'active match required'; end if;
 if p_min is null or p_max is null or p_min<=0 or p_max<p_min or p_max>=1000000000000
 or p_hours is null or p_hours not between 1 and 87600 or p_warranty is null or p_warranty not between 1 and 36 or length(coalesce(p_notes,''))>4000 then raise exception 'invalid quote'; end if;
 select * into q from public.quotes where request_id=p_request and provider_id=p for update;
 if q.id is not null and q.status<>'submitted' then raise exception 'quote is immutable'; end if;
 insert into public.quotes(request_id,provider_id,estimate_min,estimate_max,turnaround_hours,warranty_months,notes)
 values(p_request,p,p_min,p_max,p_hours,p_warranty,coalesce(p_notes,''))
 on conflict(request_id,provider_id) do update set estimate_min=excluded.estimate_min,estimate_max=excluded.estimate_max,
 turnaround_hours=excluded.turnaround_hours,warranty_months=excluded.warranty_months,notes=excluded.notes returning id into v;
 return v;
end $$;

-- Lock request before quote everywhere to avoid competing accept/withdraw deadlocks.
create or replace function public.accept_quote(p_quote_id uuid) returns uuid
language plpgsql security definer set search_path=public as $$
declare q public.quotes; r public.repair_requests; rid uuid;
begin
 select request_id into rid from public.quotes where id=p_quote_id;
 if rid is null or not public.owns_request(rid) then raise exception 'not authorized'; end if;
 select * into r from public.repair_requests where id=rid for update;
 select * into q from public.quotes where id=p_quote_id for update;
 if r.status not in ('open','quotes_received') or q.status<>'submitted' then raise exception 'quote cannot be accepted'; end if;
 if not exists(select 1 from public.request_matches where request_id=rid and provider_id=q.provider_id and status='quoted')
 or not public.provider_is_eligible(q.provider_id) then raise exception 'provider unavailable'; end if;
 update public.quotes set status=case when id=q.id then 'accepted' else 'rejected' end where request_id=rid and status='submitted';
 update public.request_matches set status='expired' where request_id=rid and provider_id<>q.provider_id and status<>'declined';
 update public.repair_requests set status='accepted',accepted_provider_id=q.provider_id where id=rid;
 insert into public.repair_jobs(request_id,quote_id) values(rid,q.id);
 return rid;
end $$;

create or replace function public.withdraw_quote(p_quote uuid) returns void
language plpgsql security definer set search_path=public as $$
declare q public.quotes; rid uuid;
begin
 select request_id into rid from public.quotes where id=p_quote;
 perform 1 from public.repair_requests where id=rid and status in ('open','quotes_received') for update;
 if not found then raise exception 'request is closed'; end if;
 select * into q from public.quotes where id=p_quote for update;
 if q.provider_id is distinct from public.provider_id_for_user() or public.provider_id_for_user() is null then raise exception 'not authorized'; end if;
 if q.status<>'submitted' then raise exception 'quote cannot be withdrawn'; end if;
 update public.quotes set status='withdrawn' where id=p_quote;
 update public.request_matches set status='declined' where request_id=rid and provider_id=q.provider_id;
end $$;
create or replace function public.decline_match(p_request uuid) returns void
language plpgsql security definer set search_path=public as $$
declare p uuid;
begin
 p:=public.provider_id_for_user(); if p is null then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status in ('open','quotes_received') for update;
 if not found then raise exception 'request is closed'; end if;
 update public.request_matches set status='declined' where request_id=p_request and provider_id=p and status in ('invited','viewed','quoted');
 if not found then raise exception 'active match required'; end if;
 update public.quotes set status='withdrawn' where request_id=p_request and provider_id=p and status='submitted';
end $$;
create or replace function public.cancel_request(p_request uuid) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not public.owns_request(p_request) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status in ('open','quotes_received') for update;
 if not found then raise exception 'request can no longer be cancelled'; end if;
 update public.repair_requests set status='cancelled' where id=p_request;
 update public.quotes set status='rejected' where request_id=p_request and status='submitted';
 update public.request_matches set status='expired' where request_id=p_request and status<>'declined';
end $$;

create or replace function public.submit_diagnosis_and_final_price(p_request uuid,p_diagnosis text,p_final_price numeric) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not (public.operates_request(p_request) or public.is_admin()) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status='diagnosis' for update;
 if not found then raise exception 'diagnosis stage required'; end if;
 if p_diagnosis is null or length(trim(p_diagnosis)) not between 5 and 8000 or p_final_price is null or p_final_price<=0 or p_final_price>=1000000000000 then raise exception 'invalid diagnosis/final price'; end if;
 update public.repair_jobs set diagnosis=trim(p_diagnosis),final_price=p_final_price,final_price_submitted_at=clock_timestamp(),customer_approved_at=null,customer_approved_by=null where request_id=p_request;
 if not found then raise exception 'job required'; end if;
 update public.repair_requests set status='awaiting_approval' where id=p_request;
end $$;
drop function public.approve_final_repair_price(uuid);
create function public.approve_final_repair_price(p_request uuid,p_expected_price numeric,p_expected_revision timestamptz) returns void
language plpgsql security definer set search_path=public as $$
declare j public.repair_jobs;
begin
 -- Even administrators cannot substitute for the customer's commercial consent.
 if not public.owns_request(p_request) then raise exception 'customer approval required'; end if;
 perform 1 from public.repair_requests where id=p_request and status='awaiting_approval' for update;
 if not found then raise exception 'request is not awaiting approval'; end if;
 select * into j from public.repair_jobs where request_id=p_request for update;
 if j.final_price is null or j.diagnosis is null or p_expected_price is distinct from j.final_price or p_expected_revision is distinct from j.final_price_submitted_at then raise exception 'price changed; refresh before approving'; end if;
 update public.repair_jobs set customer_approved_at=clock_timestamp(),customer_approved_by=auth.uid(),started_at=clock_timestamp() where id=j.id;
 update public.repair_requests set status='repairing' where id=p_request;
end $$;
create function public.reject_final_repair_price(p_request uuid,p_reason text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not public.owns_request(p_request) then raise exception 'not authorized'; end if;
 if p_reason is null or length(trim(p_reason)) not between 5 and 2000 then raise exception 'reason required'; end if;
 perform 1 from public.repair_requests where id=p_request and status='awaiting_approval' for update;
 if not found then raise exception 'request is not awaiting approval'; end if;
 insert into public.messages(request_id,sender_id,body) values(p_request,auth.uid(),'Kesin bedel reddedildi: '||trim(p_reason));
 update public.repair_requests set status='diagnosis' where id=p_request;
end $$;
create or replace function public.set_work_performed(p_request uuid,p_work text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not (public.operates_request(p_request) or public.is_admin()) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status='repairing' for update;
 if not found then raise exception 'repairing stage required'; end if;
 if p_work is null or length(trim(p_work)) not between 5 and 8000 then raise exception 'invalid work description'; end if;
 update public.repair_jobs set work_performed=trim(p_work),work_revision=work_revision+1,conditional_test_approved_id=null,conditional_test_approved_at=null where request_id=p_request;
 if not found then raise exception 'job required'; end if;
end $$;
create or replace function public.add_test_report(p_request uuid,p_result text,p_minutes int,p_details text) returns uuid
language plpgsql security definer set search_path=public as $$
declare j uuid; v uuid; revision integer;
begin
 if not (public.operates_request(p_request) or public.is_admin()) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status='testing' for update;
 if not found then raise exception 'testing stage required'; end if;
 if p_result is null or p_result not in ('pass','fail','conditional') or p_minutes is null or p_minutes not between 0 and 100000
 or p_details is null or length(trim(p_details)) not between 5 and 8000 then raise exception 'invalid test report'; end if;
 select id,work_revision into j,revision from public.repair_jobs where request_id=p_request;
 if j is null then raise exception 'job required'; end if;
 insert into public.test_reports(job_id,result,test_duration_minutes,details,work_revision) values(j,p_result,p_minutes,jsonb_build_object('summary',trim(p_details)),revision) returning id into v;
 update public.repair_jobs set conditional_test_approved_id=null,conditional_test_approved_at=null where id=j;
 return v;
end $$;
create function public.approve_conditional_test(p_request uuid,p_report uuid) returns void
language plpgsql security definer set search_path=public as $$
declare j public.repair_jobs; t public.test_reports;
begin
 if not public.owns_request(p_request) then raise exception 'customer approval required'; end if;
 perform 1 from public.repair_requests where id=p_request and status='testing' for update;
 if not found then raise exception 'testing stage required'; end if;
 select * into j from public.repair_jobs where request_id=p_request;
 select * into t from public.test_reports where job_id=j.id order by report_sequence desc limit 1;
 if t.id is distinct from p_report or t.result is distinct from 'conditional' or t.work_revision<>j.work_revision then raise exception 'latest conditional test required'; end if;
 update public.repair_jobs set conditional_test_approved_id=t.id,conditional_test_approved_at=clock_timestamp() where id=j.id;
end $$;
create or replace function public.set_repair_status(p_request_id uuid,p_status public.request_status) returns void
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j public.repair_jobs; t public.test_reports;
begin
 if not (public.operates_request(p_request_id) or public.is_admin()) then raise exception 'not authorized'; end if;
 select * into r from public.repair_requests where id=p_request_id for update;
 if p_status is null or not ((r.status='accepted' and p_status in ('in_transit','diagnosis'))
 or (r.status='in_transit' and p_status='diagnosis') or (r.status='repairing' and p_status='testing')
 or (r.status='testing' and p_status in ('repairing','return_transit','completed')) or (r.status='return_transit' and p_status='completed')) then raise exception 'invalid transition'; end if;
 select * into j from public.repair_jobs where request_id=p_request_id for update;
 if j.id is null then raise exception 'job required'; end if;
 if r.status='testing' and p_status='repairing' then
 select * into t from public.test_reports where job_id=j.id order by report_sequence desc limit 1;
 if t.id is null or t.result not in ('fail','conditional') then raise exception 'failed or conditional test required for rework'; end if;
 update public.repair_jobs set conditional_test_approved_id=null,conditional_test_approved_at=null,work_revision=work_revision+1 where id=j.id;
 end if;
 if p_status in ('testing','return_transit','completed') and (j.customer_approved_at is null or j.customer_approved_by is null or length(trim(coalesce(j.work_performed,'')))<5) then raise exception 'approval and work record required'; end if;
 if p_status in ('return_transit','completed') then
 select * into t from public.test_reports where job_id=j.id order by report_sequence desc limit 1;
 if t.id is null or t.work_revision<>j.work_revision or (t.result<>'pass' and not (t.result='conditional' and j.conditional_test_approved_id=t.id and j.conditional_test_approved_at is not null)) then raise exception 'latest passing or customer-approved conditional test required'; end if;
 end if;
 if p_status='completed' then
 update public.repair_jobs set completed_at=clock_timestamp() where id=j.id;
 insert into public.warranties(job_id,starts_on,ends_on,terms)
 select j.id,current_date,(current_date+make_interval(months=>q.warranty_months))::date,'Kabul edilen servis teklifindeki garanti süresi esas alınır.' from public.quotes q where q.id=j.quote_id;
 perform public.refresh_provider_score(r.accepted_provider_id);
 end if;
 update public.repair_requests set status=p_status where id=p_request_id;
end $$;
create or replace function public.open_warranty_claim(p_warranty uuid,p_description text) returns uuid
language plpgsql security definer set search_path=public as $$
declare w public.warranties; rid uuid; c uuid;
begin
 select j.request_id into rid from public.repair_jobs j join public.warranties wx on wx.job_id=j.id where wx.id=p_warranty;
 if not public.owns_request(rid) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=rid and status='completed' for update;
 if not found then raise exception 'completed job required'; end if;
 select * into w from public.warranties where id=p_warranty for update;
 if w.status<>'active' or current_date not between w.starts_on and w.ends_on then raise exception 'warranty is not active'; end if;
 if p_description is null or length(trim(p_description)) not between 10 and 8000 then raise exception 'invalid description'; end if;
 insert into public.support_cases(request_id,opened_by,subject,description,priority,warranty_id) values(rid,auth.uid(),'Garanti talebi',trim(p_description),'high',w.id) returning id into c;
 update public.warranties set status='claimed' where id=w.id;
 update public.repair_requests set status='warranty_case' where id=rid;
 perform public.refresh_provider_score((select accepted_provider_id from public.repair_requests where id=rid)); return c;
end $$;

create function public.admin_update_case(p_case uuid,p_status text,p_resolution text) returns void
language plpgsql security definer set search_path=public as $$
declare c public.support_cases;
begin
 if not public.is_admin() then raise exception 'not authorized'; end if;
 if p_status is null or p_status not in ('open','investigating','waiting_party','resolved','closed') or length(coalesce(p_resolution,''))>8000 then raise exception 'invalid case data'; end if;
 select * into c from public.support_cases where id=p_case for update;
 if c.id is null then raise exception 'case not found'; end if;
 if c.status in ('resolved','closed') and p_status not in ('resolved','closed') then raise exception 'closed case is immutable'; end if;
 if p_status in ('resolved','closed') and length(trim(coalesce(p_resolution,'')))<10 then raise exception 'resolution required'; end if;
 update public.support_cases set status=p_status,resolution=p_resolution,assigned_admin=auth.uid() where id=p_case;
 if c.warranty_id is not null and p_status in ('resolved','closed') then
 update public.warranties set status=case when ends_on<current_date then 'expired' else 'active' end where id=c.warranty_id;
 update public.repair_requests set status='completed' where id=c.request_id and status='warranty_case';
 end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'case_updated','support_case',p_case,jsonb_build_object('old_status',c.status,'status',p_status,'resolution',p_resolution));
end $$;

create or replace function public.refresh_provider_score(p_provider uuid) returns void
language plpgsql security definer set search_path=public as $$
declare avg_score numeric; completed int; claims int;
begin
 select avg(score) into avg_score from public.provider_ratings where provider_id=p_provider;
 select count(*) into completed from public.repair_jobs j join public.repair_requests r on r.id=j.request_id where r.accepted_provider_id=p_provider and j.completed_at is not null;
 select count(distinct c.request_id) into claims from public.support_cases c join public.repair_requests r on r.id=c.request_id where r.accepted_provider_id=p_provider and c.warranty_id is not null;
 update public.service_providers set platform_score=case when avg_score is null then null else round(avg_score*20,2) end,
 success_rate=case when completed=0 then null else round((completed-claims)::numeric/completed*100,2) end,
 warranty_return_rate=case when completed=0 then null else round(claims::numeric/completed*100,2) end where id=p_provider;
end $$;

create or replace function public.admin_set_provider_status(p_provider uuid,p_status text) returns void
language plpgsql security definer set search_path=public as $$
declare old_status text;
begin
 if not public.is_admin() then raise exception 'not authorized'; end if;
 if p_status is null or p_status not in ('pending','verified','suspended','rejected') then raise exception 'invalid status'; end if;
 select verification_status into old_status from public.service_providers where id=p_provider for update;
 if old_status is null then raise exception 'provider not found'; end if;
 if p_status='verified' and not exists(select 1 from public.provider_documents d where d.provider_id=p_provider and d.status='approved' and (d.expires_on is null or d.expires_on>=current_date)) then raise exception 'approved provider document required'; end if;
 update public.service_providers set verification_status=p_status where id=p_provider;
 insert into public.provider_verification_events(provider_id,old_status,new_status,changed_by) values(p_provider,old_status,p_status,auth.uid());
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'provider_status_changed','service_provider',p_provider,jsonb_build_object('old_status',old_status,'status',p_status));
end $$;
drop function public.admin_set_provider_document_status(uuid,text);
create function public.admin_set_provider_document_status(p_document uuid,p_status text,p_expires_on date default null) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not public.is_admin() then raise exception 'not authorized'; end if;
 if p_status is null or p_status not in ('pending','approved','rejected') then raise exception 'invalid status'; end if;
 update public.provider_documents set status=p_status,expires_on=p_expires_on where id=p_document;
 if not found then raise exception 'document not found'; end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'provider_document_status','provider_document',p_document,jsonb_build_object('status',p_status,'expires_on',p_expires_on));
end $$;

-- Profile and company settings are changed atomically and never accept a company ID from the client.
create function public.update_account_settings(p_full_name text,p_phone text,p_name text,p_city text,p_tax text,p_address text) returns void
language plpgsql security definer set search_path=public as $$
declare c uuid;
begin
 if not public.is_active_user() then raise exception 'not authorized'; end if;
 if p_full_name is null or length(trim(p_full_name)) not between 2 and 150 or length(coalesce(p_phone,''))>40 then raise exception 'invalid profile'; end if;
 select company_id into c from public.company_members where user_id=auth.uid() and member_role in ('company_admin','provider_admin');
 if c is not null then
 if not public.is_company_member(c) or p_name is null or length(trim(p_name)) not between 2 and 200 or p_city is null or length(trim(p_city)) not between 2 and 100 or length(coalesce(p_tax,''))>30 or length(coalesce(p_address,''))>500 then raise exception 'invalid company data'; end if;
 update public.companies set name=trim(p_name),city=trim(p_city),tax_number=nullif(p_tax,''),address=nullif(p_address,'') where id=c;
 update public.service_providers set public_name=trim(p_name) where company_id=c;
 end if;
 update public.profiles set full_name=trim(p_full_name),phone=nullif(p_phone,'') where id=auth.uid();
end $$;

create or replace function public.admin_set_user_active(p_user uuid,p_active boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not public.is_admin() or p_active is null then raise exception 'not authorized'; end if;
 if p_user=auth.uid() and not p_active then raise exception 'cannot suspend own admin account'; end if;
 update public.profiles set is_active=p_active where id=p_user;
 if not found then raise exception 'user not found'; end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'user_active_changed','profile',p_user,jsonb_build_object('active',p_active));
end $$;
create function public.consume_ai_scan() returns boolean
language plpgsql security definer set search_path=public as $$
declare n integer;
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active) then raise exception 'not authorized'; end if;
 insert into public.ai_scan_limits(user_id,window_start,used) values(auth.uid(),clock_timestamp(),1)
 on conflict(user_id) do update set
 used=case when ai_scan_limits.window_start<clock_timestamp()-interval '1 hour' then 1 else ai_scan_limits.used+1 end,
 window_start=case when ai_scan_limits.window_start<clock_timestamp()-interval '1 hour' then clock_timestamp() else ai_scan_limits.window_start end
 returning used into n;
 return n<=10;
end $$;
create or replace function public.admin_record_manual_transaction(p_request uuid,p_gross numeric,p_fee numeric,p_status text) returns uuid
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j public.repair_jobs; v uuid;
begin
 if not public.is_admin() then raise exception 'not authorized'; end if;
 if p_gross is null or p_fee is null or p_gross<0 or p_gross>=1000000000000 or p_fee<0 or p_fee>p_gross
 or p_status is null or p_status not in ('pending','authorized','paid','refunded','failed') then raise exception 'invalid transaction'; end if;
 select * into r from public.repair_requests where id=p_request for update;
 select * into j from public.repair_jobs where request_id=p_request;
 if r.accepted_provider_id is null or j.customer_approved_at is null then raise exception 'customer-approved job required'; end if;
 if p_gross<>j.final_price then raise exception 'gross must equal approved final price'; end if;
 insert into public.transactions(request_id,provider_id,gross_amount,platform_fee,provider_payout,status) values(p_request,r.accepted_provider_id,p_gross,p_fee,p_gross-p_fee,p_status)
 on conflict(request_id) do update set gross_amount=excluded.gross_amount,platform_fee=excluded.platform_fee,provider_payout=excluded.provider_payout,status=excluded.status returning id into v;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'manual_transaction_recorded','transaction',v,jsonb_build_object('gross',p_gross,'fee',p_fee,'status',p_status)); return v;
end $$;

-- Storage paths and ownership; no raw UUID cast and no access through unrelated request rows.
drop policy if exists request_media_storage_read on storage.objects;
drop policy if exists request_media_storage_insert on storage.objects;
drop policy if exists request_media_storage_delete on storage.objects;
drop policy if exists provider_docs_storage_read on storage.objects;
drop policy if exists provider_docs_storage_insert on storage.objects;
create policy request_media_storage_read on storage.objects for select to authenticated using(bucket_id='request-media' and public.can_view_request(public.storage_parent(name)));
create policy request_media_storage_insert on storage.objects for insert to authenticated with check(bucket_id='request-media' and owner_id=auth.uid()::text and public.can_message_request(public.storage_parent(name)));
create policy request_media_storage_delete on storage.objects for delete to authenticated using(bucket_id='request-media' and public.is_active_user()
 and owner_id=auth.uid()::text and not exists(select 1 from public.request_media m where m.storage_path=objects.name));
create policy provider_docs_storage_read on storage.objects for select to authenticated using(bucket_id='provider-docs' and public.is_active_user() and (public.is_admin() or public.storage_parent(name)=public.provider_id_for_user()));
create policy provider_docs_storage_insert on storage.objects for insert to authenticated with check(bucket_id='provider-docs' and owner_id=auth.uid()::text and public.storage_parent(name)=public.provider_id_for_user());
create policy provider_docs_storage_delete on storage.objects for delete to authenticated using(bucket_id='provider-docs' and owner_id=auth.uid()::text and public.is_active_user()
 and not exists(select 1 from public.provider_documents d where d.storage_path=objects.name));
update storage.buckets set public=false,file_size_limit=15728640,allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf','video/mp4'] where id='request-media';
update storage.buckets set public=false,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','application/pdf'] where id='provider-docs';

-- All functions default to PUBLIC execute in PostgreSQL. Explicit allowlist closes that gap.
revoke execute on all functions in schema public from public,anon,authenticated;
do $$ declare f record; begin
 for f in select oid::regprocedure as signature from pg_proc where pronamespace='public'::regnamespace and proname in (
 'is_admin','is_active_user','is_company_member','provider_id_for_user','provider_is_eligible','owns_request','operates_request','can_view_request','can_message_request','storage_parent',
 'create_company_for_current_user','update_account_settings','create_repair_request','match_request_to_providers','submit_quote','accept_quote','withdraw_quote','decline_match','cancel_request',
 'submit_diagnosis_and_final_price','approve_final_repair_price','reject_final_repair_price','set_work_performed','add_test_report','approve_conditional_test','set_repair_status','open_warranty_claim',
 'consume_ai_scan','admin_update_case','admin_set_provider_status','admin_set_provider_document_status','admin_set_user_active','admin_record_manual_transaction') loop
 execute format('grant execute on function %s to authenticated',f.signature);
 end loop;
end $$;
notify pgrst,'reload schema';
commit;
