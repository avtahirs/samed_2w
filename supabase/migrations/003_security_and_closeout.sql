-- WEONDU Servis MVP v1.3 — critical security hardening + repair closeout workflow

-- 1) Prevent privilege escalation / arbitrary company membership / provider self-verification.
revoke update on public.profiles from authenticated;
grant update (full_name, phone) on public.profiles to authenticated;

revoke insert, update, delete on public.company_members from authenticated;
revoke insert on public.companies from authenticated;

revoke insert, update on public.service_providers from authenticated;
grant update (brands, device_categories, cities, express_service, onsite_service, warranty_months) on public.service_providers to authenticated;

revoke update, delete on public.provider_documents from authenticated;
grant insert on public.provider_documents to authenticated;

revoke insert on public.audit_logs from authenticated;

-- 2) Secure onboarding: user may only create one new company membership via RPC.
create or replace function public.create_company_for_current_user(p_name text,p_city text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_company uuid; v_role public.user_role;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if exists(select 1 from public.company_members where user_id=auth.uid()) then raise exception 'membership already exists'; end if;
  if length(trim(p_name)) < 2 or length(trim(p_city)) < 2 then raise exception 'invalid company data'; end if;
  select role into v_role from public.profiles where id=auth.uid() and is_active=true;
  if v_role is null then raise exception 'inactive profile'; end if;
  insert into public.companies(name,city) values(trim(p_name),trim(p_city)) returning id into v_company;
  insert into public.company_members(company_id,user_id,member_role)
  values(v_company,auth.uid(),case when v_role='provider' then 'provider_admin' else 'company_admin' end);
  if v_role='provider' then
    insert into public.service_providers(company_id,public_name) values(v_company,trim(p_name));
  end if;
  return v_company;
end $$;
grant execute on function public.create_company_for_current_user(text,text) to authenticated;

-- 3) Admin-only status changes via SECURITY DEFINER RPCs.
create or replace function public.admin_set_provider_status(p_provider uuid,p_status text)
returns void language plpgsql security definer set search_path=public as $$
declare v_old text;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('pending','verified','suspended','rejected') then raise exception 'invalid status'; end if;
  select verification_status into v_old from public.service_providers where id=p_provider for update;
  if v_old is null then raise exception 'provider not found'; end if;
  update public.service_providers set verification_status=p_status where id=p_provider;
  insert into public.provider_verification_events(provider_id,old_status,new_status,changed_by)
  values(p_provider,v_old,p_status,auth.uid());
end $$;
grant execute on function public.admin_set_provider_status(uuid,text) to authenticated;

create or replace function public.admin_set_user_active(p_user uuid,p_active boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_user=auth.uid() and p_active=false then raise exception 'cannot suspend own admin account'; end if;
  update public.profiles set is_active=p_active where id=p_user;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),case when p_active then 'user_reactivated' else 'user_suspended' end,'profile',p_user,jsonb_build_object('active',p_active));
end $$;
grant execute on function public.admin_set_user_active(uuid,boolean) to authenticated;

-- 4) Tighten request/device integrity.
drop policy if exists requests_customer_insert on public.repair_requests;
create policy requests_customer_insert on public.repair_requests for insert to authenticated with check (
  public.is_company_member(company_id) and created_by=auth.uid()
  and exists(select 1 from public.devices d where d.id=device_id and d.company_id=company_id)
);

-- Matched providers may see the request/media for quoting, but not competitors' matches/quotes/messages/finance.
drop policy if exists matches_read on public.request_matches;
create policy matches_read on public.request_matches for select using (
  public.is_admin()
  or exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id))
  or provider_id=public.provider_id_for_user()
);

drop policy if exists quotes_read on public.quotes;
create policy quotes_read on public.quotes for select using (
  public.is_admin()
  or exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id))
  or provider_id=public.provider_id_for_user()
);

drop policy if exists quotes_provider_update on public.quotes;
create policy quotes_provider_update on public.quotes for update using (
  provider_id=public.provider_id_for_user() and status='submitted'
) with check (
  provider_id=public.provider_id_for_user() and status='submitted'
  and exists(select 1 from public.request_matches rm where rm.request_id=request_id and rm.provider_id=provider_id)
);

create or replace function public.can_message_request(p_request uuid) returns boolean
language sql stable security definer set search_path=public as $$
 select public.is_admin()
 or exists(select 1 from public.repair_requests r where r.id=p_request and public.is_company_member(r.company_id))
 or exists(select 1 from public.repair_requests r where r.id=p_request and r.accepted_provider_id=public.provider_id_for_user())
$$;

drop policy if exists messages_read on public.messages;
drop policy if exists messages_insert on public.messages;
create policy messages_read on public.messages for select using (public.can_message_request(request_id));
create policy messages_insert on public.messages for insert with check (sender_id=auth.uid() and public.can_message_request(request_id));

drop policy if exists cases_read on public.support_cases;
create policy cases_read on public.support_cases for select using (
  public.is_admin()
  or exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id))
  or exists(select 1 from public.repair_requests r where r.id=request_id and r.accepted_provider_id=public.provider_id_for_user())
);

drop policy if exists transactions_read on public.transactions;
create policy transactions_read on public.transactions for select using (
  public.is_admin()
  or exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id))
  or provider_id=public.provider_id_for_user()
);

-- Do not allow matched providers to delete customer files. Storage deletion is admin/customer-company only.
drop policy if exists request_media_storage_delete on storage.objects;
create policy request_media_storage_delete on storage.objects for delete to authenticated using (
  bucket_id='request-media' and (
    public.is_admin()
    or exists(select 1 from public.repair_requests r where r.id=(storage.foldername(name))[1]::uuid and public.is_company_member(r.company_id))
  )
);

-- Provider documents: provider may insert/read own docs; only admin may alter verification state.
drop policy if exists provider_docs_write on public.provider_documents;
create policy provider_docs_insert on public.provider_documents for insert with check (provider_id=public.provider_id_for_user());
create policy provider_docs_admin_update on public.provider_documents for update using (public.is_admin()) with check (public.is_admin());
create policy provider_docs_admin_delete on public.provider_documents for delete using (public.is_admin());

-- 5) Quote lifecycle: first quote moves request to quotes_received. Provider may withdraw own submitted quote.
create or replace function public.mark_quotes_received() returns trigger language plpgsql security definer set search_path=public as $$
begin
  update public.repair_requests set status='quotes_received' where id=new.request_id and status='open';
  update public.request_matches set status='quoted' where request_id=new.request_id and provider_id=new.provider_id;
  return new;
end $$;
drop trigger if exists trg_mark_quotes_received on public.quotes;
create trigger trg_mark_quotes_received after insert on public.quotes for each row execute function public.mark_quotes_received();

create or replace function public.withdraw_quote(p_quote uuid) returns void language plpgsql security definer set search_path=public as $$
declare q public.quotes;
begin
  select * into q from public.quotes where id=p_quote for update;
  if q.id is null then raise exception 'quote not found'; end if;
  if q.provider_id<>public.provider_id_for_user() then raise exception 'not authorized'; end if;
  if q.status<>'submitted' then raise exception 'quote cannot be withdrawn'; end if;
  update public.quotes set status='withdrawn' where id=p_quote;
end $$;
grant execute on function public.withdraw_quote(uuid) to authenticated;

create or replace function public.decline_match(p_request uuid) returns void language plpgsql security definer set search_path=public as $$
declare p uuid;
begin
  p:=public.provider_id_for_user();
  if p is null then raise exception 'provider not found'; end if;
  update public.request_matches set status='declined' where request_id=p_request and provider_id=p;
  if not found then raise exception 'match not found'; end if;
end $$;
grant execute on function public.decline_match(uuid) to authenticated;

create or replace function public.cancel_request(p_request uuid) returns void language plpgsql security definer set search_path=public as $$
declare r public.repair_requests;
begin
  select * into r from public.repair_requests where id=p_request for update;
  if r.id is null then raise exception 'request not found'; end if;
  if not public.is_company_member(r.company_id) and not public.is_admin() then raise exception 'not authorized'; end if;
  if r.status not in ('open','quotes_received') then raise exception 'request can no longer be cancelled'; end if;
  update public.repair_requests set status='cancelled' where id=p_request;
  update public.quotes set status='rejected' where request_id=p_request and status='submitted';
end $$;
grant execute on function public.cancel_request(uuid) to authenticated;

-- 6) Diagnosis/final price/customer approval workflow.
alter table public.repair_jobs add column if not exists final_price_submitted_at timestamptz;
alter table public.repair_jobs add column if not exists customer_approved_at timestamptz;
alter table public.repair_jobs add column if not exists customer_approved_by uuid references public.profiles(id);

create or replace function public.submit_diagnosis_and_final_price(p_request uuid,p_diagnosis text,p_final_price numeric)
returns void language plpgsql security definer set search_path=public as $$
declare r public.repair_requests;
begin
  select * into r from public.repair_requests where id=p_request for update;
  if r.id is null then raise exception 'request not found'; end if;
  if r.accepted_provider_id<>public.provider_id_for_user() and not public.is_admin() then raise exception 'not authorized'; end if;
  if r.status not in ('diagnosis','in_transit') then raise exception 'request is not in diagnosis stage'; end if;
  if length(trim(coalesce(p_diagnosis,'')))<5 or p_final_price<=0 then raise exception 'invalid diagnosis/final price'; end if;
  update public.repair_jobs set diagnosis=trim(p_diagnosis),final_price=p_final_price,final_price_submitted_at=now() where request_id=p_request;
  update public.repair_requests set status='awaiting_approval' where id=p_request;
end $$;
grant execute on function public.submit_diagnosis_and_final_price(uuid,text,numeric) to authenticated;

create or replace function public.approve_final_repair_price(p_request uuid)
returns void language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j public.repair_jobs;
begin
  select * into r from public.repair_requests where id=p_request for update;
  if r.id is null then raise exception 'request not found'; end if;
  if not public.is_company_member(r.company_id) and not public.is_admin() then raise exception 'not authorized'; end if;
  if r.status<>'awaiting_approval' then raise exception 'request is not awaiting approval'; end if;
  select * into j from public.repair_jobs where request_id=p_request for update;
  if j.final_price is null or j.diagnosis is null then raise exception 'diagnosis/final price missing'; end if;
  update public.repair_jobs set customer_approved_at=now(),customer_approved_by=auth.uid(),started_at=coalesce(started_at,now()) where request_id=p_request;
  update public.repair_requests set status='repairing' where id=p_request;
end $$;
grant execute on function public.approve_final_repair_price(uuid) to authenticated;

create or replace function public.set_work_performed(p_request uuid,p_work text)
returns void language plpgsql security definer set search_path=public as $$
declare r public.repair_requests;
begin
  select * into r from public.repair_requests where id=p_request;
  if r.id is null then raise exception 'request not found'; end if;
  if r.accepted_provider_id<>public.provider_id_for_user() and not public.is_admin() then raise exception 'not authorized'; end if;
  if length(trim(coalesce(p_work,'')))<5 then raise exception 'work description too short'; end if;
  update public.repair_jobs set work_performed=trim(p_work) where request_id=p_request;
end $$;
grant execute on function public.set_work_performed(uuid,text) to authenticated;

create or replace function public.add_test_report(p_request uuid,p_result text,p_minutes int,p_details text)
returns uuid language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j uuid; v_id uuid;
begin
  select * into r from public.repair_requests where id=p_request;
  if r.id is null then raise exception 'request not found'; end if;
  if r.accepted_provider_id<>public.provider_id_for_user() and not public.is_admin() then raise exception 'not authorized'; end if;
  if p_result not in ('pass','fail','conditional') then raise exception 'invalid result'; end if;
  select id into j from public.repair_jobs where request_id=p_request;
  if j is null then raise exception 'job not found'; end if;
  insert into public.test_reports(job_id,result,test_duration_minutes,details)
  values(j,p_result,p_minutes,jsonb_build_object('summary',coalesce(p_details,''))) returning id into v_id;
  return v_id;
end $$;
grant execute on function public.add_test_report(uuid,text,int,text) to authenticated;

-- Replace permissive status RPC with a state machine. awaiting_approval/repairing are controlled by dedicated RPCs.
create or replace function public.set_repair_status(p_request_id uuid,p_status public.request_status) returns void
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j public.repair_jobs; has_report boolean;
begin
  select * into r from public.repair_requests where id=p_request_id for update;
  if r.id is null then raise exception 'request not found'; end if;
  if not public.is_admin() and r.accepted_provider_id<>public.provider_id_for_user() then raise exception 'not authorized'; end if;
  if p_status in ('awaiting_approval','repairing','accepted','open','quotes_received','cancelled','warranty_case') then raise exception 'use dedicated workflow'; end if;

  if r.status='accepted' and p_status not in ('in_transit','diagnosis') then raise exception 'invalid transition'; end if;
  if r.status='in_transit' and p_status<>'diagnosis' then raise exception 'invalid transition'; end if;
  if r.status='repairing' and p_status<>'testing' then raise exception 'invalid transition'; end if;
  if r.status='testing' and p_status not in ('return_transit','completed') then raise exception 'invalid transition'; end if;
  if r.status='return_transit' and p_status<>'completed' then raise exception 'invalid transition'; end if;
  if r.status not in ('accepted','in_transit','repairing','testing','return_transit') then raise exception 'invalid current status'; end if;

  if p_status='completed' then
    select * into j from public.repair_jobs where request_id=p_request_id;
    select exists(select 1 from public.test_reports tr where tr.job_id=j.id and tr.result in ('pass','conditional')) into has_report;
    if j.work_performed is null or length(trim(j.work_performed))<5 then raise exception 'work performed is required'; end if;
    if not has_report then raise exception 'passing/conditional test report required'; end if;
    update public.repair_jobs set completed_at=coalesce(completed_at,now()) where request_id=p_request_id;
    insert into public.warranties(job_id,starts_on,ends_on,terms,status)
    select j.id,current_date,current_date + (q.warranty_months||' months')::interval,
           'Kabul edilen servis teklifindeki garanti süresi esas alınır.','active'
    from public.quotes q where q.id=j.quote_id
    on conflict(job_id) do nothing;
  end if;
  update public.repair_requests set status=p_status where id=p_request_id;
end $$;

-- 7) Warranty claim workflow.
create or replace function public.open_warranty_claim(p_warranty uuid,p_description text)
returns uuid language plpgsql security definer set search_path=public as $$
declare w public.warranties; j public.repair_jobs; r public.repair_requests; c uuid;
begin
  select * into w from public.warranties where id=p_warranty for update;
  if w.id is null then raise exception 'warranty not found'; end if;
  select * into j from public.repair_jobs where id=w.job_id;
  select * into r from public.repair_requests where id=j.request_id;
  if not public.is_company_member(r.company_id) then raise exception 'not authorized'; end if;
  if w.status<>'active' or w.ends_on<current_date then raise exception 'warranty is not active'; end if;
  insert into public.support_cases(request_id,opened_by,subject,description,priority)
  values(r.id,auth.uid(),'Garanti talebi',p_description,'high') returning id into c;
  update public.warranties set status='claimed' where id=w.id;
  update public.repair_requests set status='warranty_case' where id=r.id;
  return c;
end $$;
grant execute on function public.open_warranty_claim(uuid,text) to authenticated;

-- 8) Notifications for diagnosis/final-price approval.
create or replace function public.notify_request_status_change() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.status is distinct from old.status then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'status','İş durumu güncellendi','Yeni durum: '||new.status::text,'repair_request',new.id
    from public.company_members cm where cm.company_id=new.company_id;
    if new.accepted_provider_id is not null then
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      select cm.user_id,'status','İş durumu güncellendi','Yeni durum: '||new.status::text,'repair_request',new.id
      from public.service_providers sp join public.company_members cm on cm.company_id=sp.company_id
      where sp.id=new.accepted_provider_id;
    end if;
  end if;
  return new;
end $$;

-- 9) Useful indexes for operational views.
create index if not exists idx_jobs_request on public.repair_jobs(request_id);
create index if not exists idx_warranties_status_end on public.warranties(status,ends_on);
create index if not exists idx_cases_status_created on public.support_cases(status,created_at desc);

-- 10) Record B2B terms for all users and provider terms separately for provider accounts.
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare r public.user_role;
begin
  r := coalesce((new.raw_user_meta_data->>'role')::public.user_role,'customer');
  insert into public.profiles(id,role,full_name)
  values(new.id,r,new.raw_user_meta_data->>'full_name') on conflict(id) do nothing;
  insert into public.notification_preferences(user_id) values(new.id) on conflict(user_id) do nothing;
  if new.raw_user_meta_data ? 'privacy_version' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'privacy_notice_seen',new.raw_user_meta_data->>'privacy_version',true,'signup');
  end if;
  if new.raw_user_meta_data ? 'terms_version' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'terms_accepted',new.raw_user_meta_data->>'terms_version',true,'signup');
  end if;
  if r='provider' and new.raw_user_meta_data ? 'provider_terms_version' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'provider_terms_accepted',new.raw_user_meta_data->>'provider_terms_version',true,'signup');
  end if;
  return new;
end $$;

-- 11) Provider document review.
create or replace function public.admin_set_provider_document_status(p_document uuid,p_status text)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('pending','approved','rejected') then raise exception 'invalid status'; end if;
  update public.provider_documents set status=p_status where id=p_document;
  if not found then raise exception 'document not found'; end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'provider_document_status','provider_document',p_document,jsonb_build_object('status',p_status));
end $$;
grant execute on function public.admin_set_provider_document_status(uuid,text) to authenticated;

-- 12) Customer ratings and provider score.
create table if not exists public.provider_ratings (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references public.repair_requests(id) on delete cascade,
  provider_id uuid not null references public.service_providers(id),
  created_by uuid not null references public.profiles(id),
  score int not null check(score between 1 and 5),
  comment text,
  created_at timestamptz not null default now()
);
alter table public.provider_ratings enable row level security;
create policy ratings_read on public.provider_ratings for select using (
  public.is_admin() or provider_id=public.provider_id_for_user()
  or exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id))
);
create policy ratings_insert on public.provider_ratings for insert with check (
  created_by=auth.uid()
  and exists(select 1 from public.repair_requests r where r.id=request_id and r.status='completed' and r.accepted_provider_id=provider_id and public.is_company_member(r.company_id))
);

create or replace function public.refresh_provider_score(p_provider uuid) returns void
language plpgsql security definer set search_path=public as $$
declare avg_score numeric; total_completed int; warranty_claims int;
begin
  select avg(score)::numeric(5,2) into avg_score from public.provider_ratings where provider_id=p_provider;
  select count(*) into total_completed from public.repair_requests where accepted_provider_id=p_provider and status in ('completed','warranty_case');
  select count(*) into warranty_claims from public.repair_requests where accepted_provider_id=p_provider and status='warranty_case';
  update public.service_providers set
    platform_score=case when avg_score is null then platform_score else round(avg_score*20,2) end,
    success_rate=case when total_completed=0 then null else round(((total_completed-warranty_claims)::numeric/total_completed)*100,2) end,
    warranty_return_rate=case when total_completed=0 then null else round((warranty_claims::numeric/total_completed)*100,2) end
  where id=p_provider;
end $$;

create or replace function public.on_rating_change() returns trigger language plpgsql security definer set search_path=public as $$
begin perform public.refresh_provider_score(new.provider_id); return new; end $$;
drop trigger if exists trg_rating_refresh on public.provider_ratings;
create trigger trg_rating_refresh after insert or update on public.provider_ratings for each row execute function public.on_rating_change();

-- 13) Manual pilot finance ledger.
create or replace function public.admin_record_manual_transaction(p_request uuid,p_gross numeric,p_fee numeric,p_status text)
returns uuid language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; v_id uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_gross<0 or p_fee<0 or p_fee>p_gross then raise exception 'invalid amount'; end if;
  if p_status not in ('pending','authorized','paid','refunded','failed') then raise exception 'invalid status'; end if;
  select * into r from public.repair_requests where id=p_request;
  if r.id is null or r.accepted_provider_id is null then raise exception 'accepted request required'; end if;
  select id into v_id from public.transactions where request_id=p_request order by created_at desc limit 1;
  if v_id is null then
    insert into public.transactions(request_id,provider_id,gross_amount,platform_fee,provider_payout,status)
    values(p_request,r.accepted_provider_id,p_gross,p_fee,p_gross-p_fee,p_status) returning id into v_id;
  else
    update public.transactions set gross_amount=p_gross,platform_fee=p_fee,provider_payout=p_gross-p_fee,status=p_status where id=v_id;
  end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'manual_transaction_recorded','transaction',v_id,jsonb_build_object('gross',p_gross,'fee',p_fee,'status',p_status));
  return v_id;
end $$;
grant execute on function public.admin_record_manual_transaction(uuid,numeric,numeric,text) to authenticated;
