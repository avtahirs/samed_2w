-- WEONDU Servis MVP v1.1 — initial production schema
create extension if not exists pgcrypto;

do $$ begin create type public.user_role as enum ('customer','provider','admin'); exception when duplicate_object then null; end $$;
do $$ begin create type public.request_status as enum ('open','quotes_received','accepted','in_transit','diagnosis','awaiting_approval','repairing','testing','return_transit','completed','cancelled','warranty_case'); exception when duplicate_object then null; end $$;
do $$ begin create type public.urgency_level as enum ('normal','urgent','production_stopped'); exception when duplicate_object then null; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.user_role not null default 'customer',
  full_name text,
  phone text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  tax_number text,
  city text,
  address text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.company_members (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  member_role text not null default 'member',
  created_at timestamptz not null default now(),
  primary key(company_id,user_id)
);
create table if not exists public.service_providers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null unique references public.companies(id) on delete cascade,
  public_name text not null default 'Teknik Servis',
  verification_status text not null default 'pending' check (verification_status in ('pending','verified','suspended','rejected')),
  brands text[] not null default '{}',
  device_categories text[] not null default '{}',
  cities text[] not null default '{}',
  express_service boolean not null default false,
  onsite_service boolean not null default false,
  warranty_months int not null default 6 check (warranty_months between 1 and 36),
  platform_score numeric(5,2),
  response_minutes_avg int,
  success_rate numeric(5,2),
  warranty_return_rate numeric(5,2),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.provider_documents (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.service_providers(id) on delete cascade,
  doc_type text not null,
  storage_path text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  expires_on date,
  created_at timestamptz not null default now()
);
create table if not exists public.devices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  brand text not null,
  model text not null,
  serial_number text,
  category text not null,
  qr_token uuid not null default gen_random_uuid() unique,
  notes text,
  created_at timestamptz not null default now()
);
create table if not exists public.repair_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id),
  device_id uuid not null references public.devices(id),
  created_by uuid not null references public.profiles(id),
  status public.request_status not null default 'open',
  urgency public.urgency_level not null default 'normal',
  error_code text,
  description text not null,
  production_loss_per_hour numeric(14,2) check (production_loss_per_hour is null or production_loss_per_hour >= 0),
  city text not null,
  accepted_provider_id uuid references public.service_providers(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.request_media (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  storage_path text not null,
  media_type text not null check (media_type in ('image','video','document')),
  created_at timestamptz not null default now()
);
create table if not exists public.request_matches (
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  provider_id uuid not null references public.service_providers(id) on delete cascade,
  match_score numeric(5,2),
  reason jsonb not null default '{}'::jsonb,
  status text not null default 'invited' check (status in ('invited','viewed','quoted','declined','expired')),
  created_at timestamptz not null default now(),
  primary key(request_id,provider_id)
);
create table if not exists public.quotes (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  provider_id uuid not null references public.service_providers(id),
  estimate_min numeric(14,2) not null check (estimate_min > 0),
  estimate_max numeric(14,2) not null check (estimate_max >= estimate_min),
  turnaround_hours int not null check (turnaround_hours > 0),
  warranty_months int not null check (warranty_months between 1 and 36),
  express_available boolean not null default false,
  notes text,
  status text not null default 'submitted' check (status in ('submitted','accepted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(request_id,provider_id)
);
create table if not exists public.repair_jobs (
  id uuid primary key default gen_random_uuid(),
  request_id uuid unique not null references public.repair_requests(id) on delete cascade,
  quote_id uuid references public.quotes(id),
  final_price numeric(14,2),
  diagnosis text,
  work_performed text,
  started_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.test_reports (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.repair_jobs(id) on delete cascade,
  result text not null check(result in ('pass','fail','conditional')),
  test_duration_minutes int,
  details jsonb not null default '{}'::jsonb,
  document_path text,
  created_at timestamptz not null default now()
);
create table if not exists public.warranties (
  id uuid primary key default gen_random_uuid(),
  job_id uuid unique not null references public.repair_jobs(id) on delete cascade,
  starts_on date not null,
  ends_on date not null,
  terms text,
  status text not null default 'active' check (status in ('active','expired','claimed','void'))
);
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  sender_id uuid not null references public.profiles(id),
  sender_name text,
  sender_role public.user_role,
  body text not null check (char_length(body) between 1 and 4000),
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null,
  title text not null,
  body text,
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.support_cases (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  description text not null,
  priority text not null default 'normal' check (priority in ('low','normal','high','critical')),
  status text not null default 'open' check (status in ('open','investigating','waiting_party','resolved','closed')),
  resolution text,
  assigned_admin uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.repair_requests(id),
  provider_id uuid not null references public.service_providers(id),
  gross_amount numeric(14,2) not null,
  platform_fee numeric(14,2) not null default 0,
  provider_payout numeric(14,2) not null default 0,
  currency text not null default 'TRY',
  status text not null default 'pending' check (status in ('pending','authorized','paid','refunded','failed')),
  external_payment_id text,
  created_at timestamptz not null default now()
);
create table if not exists public.audit_logs (
  id bigserial primary key,
  actor_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_requests_company on public.repair_requests(company_id,created_at desc);
create index if not exists idx_requests_status on public.repair_requests(status,urgency);
create index if not exists idx_matches_provider on public.request_matches(provider_id,created_at desc);
create index if not exists idx_quotes_request on public.quotes(request_id);
create index if not exists idx_messages_request on public.messages(request_id,created_at);
create index if not exists idx_notifications_user on public.notifications(user_id,read_at,created_at desc);

create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.profiles(id,role,full_name)
  values(new.id, coalesce((new.raw_user_meta_data->>'role')::public.user_role,'customer'), new.raw_user_meta_data->>'full_name')
  on conflict(id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='admin' and p.is_active)
$$;
create or replace function public.is_company_member(p_company uuid) returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.company_members m where m.company_id=p_company and m.user_id=auth.uid())
$$;
create or replace function public.provider_id_for_user() returns uuid language sql stable security definer set search_path=public as $$
 select sp.id from public.service_providers sp join public.company_members cm on cm.company_id=sp.company_id where cm.user_id=auth.uid() limit 1
$$;
create or replace function public.can_view_request(p_request uuid) returns boolean language sql stable security definer set search_path=public as $$
 select public.is_admin()
 or exists(select 1 from public.repair_requests r where r.id=p_request and public.is_company_member(r.company_id))
 or exists(select 1 from public.request_matches rm where rm.request_id=p_request and rm.provider_id=public.provider_id_for_user())
 or exists(select 1 from public.repair_requests r where r.id=p_request and r.accepted_provider_id=public.provider_id_for_user())
$$;

create or replace function public.fill_message_sender() returns trigger language plpgsql security definer set search_path=public as $$
begin
  select full_name,role into new.sender_name,new.sender_role from public.profiles where id=new.sender_id;
  return new;
end $$;
drop trigger if exists trg_message_sender on public.messages;
create trigger trg_message_sender before insert on public.messages for each row execute function public.fill_message_sender();

create or replace function public.match_request_to_providers(p_request_id uuid) returns integer language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; d public.devices; inserted_count integer;
begin
  select * into r from public.repair_requests where id=p_request_id;
  if r.id is null or (not public.is_company_member(r.company_id) and not public.is_admin()) then raise exception 'not authorized'; end if;
  select * into d from public.devices where id=r.device_id;
  insert into public.request_matches(request_id,provider_id,match_score,reason)
  select r.id, sp.id,
    least(100,
      (case when d.brand = any(sp.brands) then 35 else 0 end) +
      (case when d.category = any(sp.device_categories) then 35 else 0 end) +
      (case when r.city = any(sp.cities) then 15 else 5 end) +
      (case when r.urgency='production_stopped' and sp.express_service then 10 else 0 end) +
      coalesce(sp.platform_score,50)/10
    )::numeric(5,2),
    jsonb_build_object('brand',d.brand,'category',d.category,'city',r.city,'urgent',r.urgency)
  from public.service_providers sp
  where sp.verification_status='verified'
    and (cardinality(sp.brands)=0 or d.brand=any(sp.brands))
    and (cardinality(sp.device_categories)=0 or d.category=any(sp.device_categories))
  order by 3 desc
  limit 5
  on conflict(request_id,provider_id) do nothing;
  get diagnostics inserted_count = row_count;
  return inserted_count;
end $$;

grant execute on function public.match_request_to_providers(uuid) to authenticated;

-- RLS
alter table public.profiles enable row level security;
alter table public.companies enable row level security;
alter table public.company_members enable row level security;
alter table public.service_providers enable row level security;
alter table public.provider_documents enable row level security;
alter table public.devices enable row level security;
alter table public.repair_requests enable row level security;
alter table public.request_media enable row level security;
alter table public.request_matches enable row level security;
alter table public.quotes enable row level security;
alter table public.repair_jobs enable row level security;
alter table public.test_reports enable row level security;
alter table public.warranties enable row level security;
alter table public.messages enable row level security;
alter table public.notifications enable row level security;
alter table public.support_cases enable row level security;
alter table public.transactions enable row level security;
alter table public.audit_logs enable row level security;

-- Profiles: self; admin all.
create policy profiles_self_select on public.profiles for select using (id=auth.uid() or public.is_admin());
create policy profiles_self_update on public.profiles for update using (id=auth.uid() or public.is_admin()) with check (id=auth.uid() or public.is_admin());

-- Company/member setup and visibility.
create policy companies_member_select on public.companies for select using (public.is_company_member(id) or public.is_admin());
create policy companies_authenticated_insert on public.companies for insert to authenticated with check (true);
create policy companies_member_update on public.companies for update using (public.is_company_member(id) or public.is_admin());
create policy members_self_select on public.company_members for select using (user_id=auth.uid() or public.is_company_member(company_id) or public.is_admin());
create policy members_self_insert on public.company_members for insert to authenticated with check (user_id=auth.uid() or public.is_admin());
create policy members_admin_update on public.company_members for update using (public.is_admin());

-- Providers are visible to authenticated users; writes only own/admin.
create policy providers_read on public.service_providers for select to authenticated using (verification_status='verified' or public.is_company_member(company_id) or public.is_admin());
create policy providers_own_insert on public.service_providers for insert to authenticated with check (public.is_company_member(company_id) or public.is_admin());
create policy providers_own_update on public.service_providers for update using (public.is_company_member(company_id) or public.is_admin()) with check (public.is_company_member(company_id) or public.is_admin());
create policy provider_docs_read on public.provider_documents for select using (provider_id=public.provider_id_for_user() or public.is_admin());
create policy provider_docs_write on public.provider_documents for all using (provider_id=public.provider_id_for_user() or public.is_admin()) with check (provider_id=public.provider_id_for_user() or public.is_admin());

-- Devices and requests.
create policy devices_member_all on public.devices for all using (public.is_company_member(company_id) or public.is_admin()) with check (public.is_company_member(company_id) or public.is_admin());
create policy requests_read on public.repair_requests for select using (public.can_view_request(id));
create policy requests_customer_insert on public.repair_requests for insert to authenticated with check (public.is_company_member(company_id) and created_by=auth.uid());
create policy requests_customer_update on public.repair_requests for update using (public.is_company_member(company_id) or public.is_admin() or accepted_provider_id=public.provider_id_for_user());
create policy media_read on public.request_media for select using (public.can_view_request(request_id));
create policy media_insert on public.request_media for insert with check (uploaded_by=auth.uid() and public.can_view_request(request_id));
create policy matches_read on public.request_matches for select using (public.can_view_request(request_id));
create policy matches_admin on public.request_matches for all using (public.is_admin()) with check (public.is_admin());

-- Quotes.
create policy quotes_read on public.quotes for select using (public.can_view_request(request_id));
create policy quotes_provider_insert on public.quotes for insert with check (provider_id=public.provider_id_for_user() and exists(select 1 from public.request_matches rm where rm.request_id=request_id and rm.provider_id=provider_id));
create policy quotes_provider_update on public.quotes for update using (provider_id=public.provider_id_for_user() or public.is_admin()) with check (provider_id=public.provider_id_for_user() or public.is_admin());
create policy quotes_customer_update on public.quotes for update using (exists(select 1 from public.repair_requests r where r.id=request_id and public.is_company_member(r.company_id)) or public.is_admin());

-- Job / reports / warranties.
create policy jobs_read on public.repair_jobs for select using (public.can_view_request(request_id));
create policy jobs_customer_insert on public.repair_jobs for insert with check (public.can_view_request(request_id));
create policy jobs_participant_update on public.repair_jobs for update using (public.can_view_request(request_id));
create policy reports_read on public.test_reports for select using (exists(select 1 from public.repair_jobs j where j.id=job_id and public.can_view_request(j.request_id)));
create policy reports_provider_write on public.test_reports for insert with check (exists(select 1 from public.repair_jobs j join public.repair_requests r on r.id=j.request_id where j.id=job_id and (r.accepted_provider_id=public.provider_id_for_user() or public.is_admin())));
create policy warranties_read on public.warranties for select using (exists(select 1 from public.repair_jobs j where j.id=job_id and public.can_view_request(j.request_id)));
create policy warranties_admin_write on public.warranties for all using (public.is_admin()) with check (public.is_admin());

-- Messages / notifications / cases.
create policy messages_read on public.messages for select using (public.can_view_request(request_id));
create policy messages_insert on public.messages for insert with check (sender_id=auth.uid() and public.can_view_request(request_id));
create policy notifications_self on public.notifications for select using (user_id=auth.uid() or public.is_admin());
create policy notifications_self_update on public.notifications for update using (user_id=auth.uid() or public.is_admin());
create policy notifications_participant_insert on public.notifications for insert to authenticated with check (public.is_admin() or user_id=auth.uid() or entity_type='repair_request');
create policy cases_read on public.support_cases for select using (public.can_view_request(request_id) or public.is_admin());
create policy cases_open on public.support_cases for insert with check (opened_by=auth.uid() and public.can_view_request(request_id));
create policy cases_admin_update on public.support_cases for update using (public.is_admin());

-- Financial/audit.
create policy transactions_read on public.transactions for select using (public.is_admin() or public.can_view_request(request_id));
create policy transactions_admin_write on public.transactions for all using (public.is_admin()) with check (public.is_admin());
create policy audit_admin_read on public.audit_logs for select using (public.is_admin());
create policy audit_admin_insert on public.audit_logs for insert with check (public.is_admin() or actor_id=auth.uid());

-- Storage buckets and request-media rules. Private buckets only.
insert into storage.buckets(id,name,public) values('request-media','request-media',false) on conflict(id) do nothing;
insert into storage.buckets(id,name,public) values('provider-docs','provider-docs',false) on conflict(id) do nothing;

create policy request_media_storage_read on storage.objects for select to authenticated using (
 bucket_id='request-media' and public.can_view_request((storage.foldername(name))[1]::uuid)
);
create policy request_media_storage_insert on storage.objects for insert to authenticated with check (
 bucket_id='request-media' and public.can_view_request((storage.foldername(name))[1]::uuid)
);
create policy request_media_storage_delete on storage.objects for delete to authenticated using (
 bucket_id='request-media' and (public.can_view_request((storage.foldername(name))[1]::uuid) or public.is_admin())
);

-- updated_at utility
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$ begin new.updated_at=now();return new;end $$;
do $$ begin
 create trigger trg_profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();
exception when duplicate_object then null; end $$;
do $$ begin create trigger trg_providers_touch before update on public.service_providers for each row execute function public.touch_updated_at(); exception when duplicate_object then null; end $$;
do $$ begin create trigger trg_requests_touch before update on public.repair_requests for each row execute function public.touch_updated_at(); exception when duplicate_object then null; end $$;
do $$ begin create trigger trg_quotes_touch before update on public.quotes for each row execute function public.touch_updated_at(); exception when duplicate_object then null; end $$;
do $$ begin create trigger trg_jobs_touch before update on public.repair_jobs for each row execute function public.touch_updated_at(); exception when duplicate_object then null; end $$;
do $$ begin create trigger trg_cases_touch before update on public.support_cases for each row execute function public.touch_updated_at(); exception when duplicate_object then null; end $$;

-- Additional narrowly-scoped visibility for transaction participants.
create policy companies_verified_provider_name_read on public.companies for select to authenticated using (
  exists(select 1 from public.service_providers sp where sp.company_id=id and sp.verification_status='verified')
);
create policy devices_request_participant_read on public.devices for select to authenticated using (
  exists(select 1 from public.repair_requests r where r.device_id=id and public.can_view_request(r.id))
);

-- Server-side notifications: callers cannot notify arbitrary users.
drop policy if exists notifications_participant_insert on public.notifications;
create policy notifications_self_insert on public.notifications for insert to authenticated with check (user_id=auth.uid() or public.is_admin());

create or replace function public.notify_new_match() returns trigger language plpgsql security definer set search_path=public as $$
declare uid uuid;
begin
  for uid in select cm.user_id from public.company_members cm join public.service_providers sp on sp.company_id=cm.company_id where sp.id=new.provider_id loop
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(uid,'new_job','Yeni servis talebi','Uzmanlığınızla eşleşen yeni bir arıza talebi var.','repair_request',new.request_id);
  end loop;
  return new;
end $$;
drop trigger if exists trg_notify_match on public.request_matches;
create trigger trg_notify_match after insert on public.request_matches for each row execute function public.notify_new_match();

create or replace function public.notify_new_quote() returns trigger language plpgsql security definer set search_path=public as $$
declare uid uuid;
begin
  select r.created_by into uid from public.repair_requests r where r.id=new.request_id;
  if uid is not null then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(uid,'quote','Yeni teklif geldi','Servis talebinize yeni bir teklif gönderildi.','repair_request',new.request_id);
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_quote on public.quotes;
create trigger trg_notify_quote after insert on public.quotes for each row execute function public.notify_new_quote();

create or replace function public.notify_new_message() returns trigger language plpgsql security definer set search_path=public as $$
declare uid uuid;
begin
  -- Notify customer creator unless sender is customer.
  select r.created_by into uid from public.repair_requests r where r.id=new.request_id;
  if uid is not null and uid<>new.sender_id then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(uid,'message','Yeni mesaj','Servis talebinizde yeni mesaj var.','repair_request',new.request_id);
  end if;
  -- Notify members of accepted/matched provider, excluding sender.
  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select distinct cm.user_id,'message','Yeni mesaj','Müşteriden yeni mesaj var.','repair_request',new.request_id
  from public.request_matches rm
  join public.service_providers sp on sp.id=rm.provider_id
  join public.company_members cm on cm.company_id=sp.company_id
  where rm.request_id=new.request_id and cm.user_id<>new.sender_id
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists trg_notify_message on public.messages;
create trigger trg_notify_message after insert on public.messages for each row execute function public.notify_new_message();

-- Harden critical state transitions: clients cannot arbitrarily edit quote/request identity or protected fields.
drop policy if exists quotes_customer_update on public.quotes;
drop policy if exists requests_customer_update on public.repair_requests;
drop policy if exists jobs_customer_insert on public.repair_jobs;
drop policy if exists jobs_participant_update on public.repair_jobs;
drop policy if exists quotes_provider_update on public.quotes;
create policy quotes_provider_update on public.quotes for update using (
  provider_id=public.provider_id_for_user() or public.is_admin()
) with check (
  public.is_admin() or (provider_id=public.provider_id_for_user() and exists(select 1 from public.request_matches rm where rm.request_id=request_id and rm.provider_id=provider_id))
);
create policy requests_admin_update on public.repair_requests for update using (public.is_admin()) with check(public.is_admin());
create policy jobs_admin_update on public.repair_jobs for update using (public.is_admin()) with check(public.is_admin());

create or replace function public.accept_quote(p_quote_id uuid) returns uuid language plpgsql security definer set search_path=public as $$
declare q public.quotes; r public.repair_requests;
begin
  select * into q from public.quotes where id=p_quote_id for update;
  if q.id is null then raise exception 'quote not found'; end if;
  select * into r from public.repair_requests where id=q.request_id for update;
  if not public.is_company_member(r.company_id) and not public.is_admin() then raise exception 'not authorized'; end if;
  if r.status not in ('open','quotes_received') then raise exception 'request not accepting quotes'; end if;
  update public.quotes set status=case when id=q.id then 'accepted' else 'rejected' end where request_id=q.request_id and status='submitted';
  update public.repair_requests set status='accepted',accepted_provider_id=q.provider_id where id=q.request_id;
  insert into public.repair_jobs(request_id,quote_id) values(q.request_id,q.id) on conflict(request_id) do update set quote_id=excluded.quote_id;
  return q.request_id;
end $$;
grant execute on function public.accept_quote(uuid) to authenticated;

create or replace function public.set_repair_status(p_request_id uuid,p_status public.request_status) returns void language plpgsql security definer set search_path=public as $$
declare r public.repair_requests;
begin
  if p_status not in ('in_transit','diagnosis','awaiting_approval','repairing','testing','return_transit','completed') then raise exception 'invalid status transition'; end if;
  select * into r from public.repair_requests where id=p_request_id for update;
  if r.id is null then raise exception 'request not found'; end if;
  if not public.is_admin() and r.accepted_provider_id<>public.provider_id_for_user() then raise exception 'not authorized'; end if;
  update public.repair_requests set status=p_status where id=p_request_id;
  if p_status='completed' then update public.repair_jobs set completed_at=coalesce(completed_at,now()) where request_id=p_request_id; end if;
end $$;
grant execute on function public.set_repair_status(uuid,public.request_status) to authenticated;

-- Provider document private storage: only owning provider company and admins.
create policy provider_docs_storage_read on storage.objects for select to authenticated using (
  bucket_id='provider-docs' and (
    public.is_admin() or exists(select 1 from public.service_providers sp where sp.id=(storage.foldername(name))[1]::uuid and public.is_company_member(sp.company_id))
  )
);
create policy provider_docs_storage_insert on storage.objects for insert to authenticated with check (
  bucket_id='provider-docs' and exists(select 1 from public.service_providers sp where sp.id=(storage.foldername(name))[1]::uuid and public.is_company_member(sp.company_id))
);

-- Do not expose provider company tax/address data to customers; public identity lives on service_providers.public_name.
drop policy if exists companies_verified_provider_name_read on public.companies;
