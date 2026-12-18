-- WEONDU Servis MVP v1.2 — security hardening, consent evidence and operational history

create table if not exists public.legal_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  consent_type text not null check (consent_type in ('privacy_notice_seen','terms_accepted','provider_terms_accepted','marketing_email','marketing_sms','international_transfer_consent')),
  version text not null,
  granted boolean not null,
  source text not null default 'web',
  ip_hash text,
  user_agent text,
  created_at timestamptz not null default now()
);
create index if not exists idx_legal_consents_user on public.legal_consents(user_id,consent_type,created_at desc);

create table if not exists public.job_status_history (
  id bigserial primary key,
  request_id uuid not null references public.repair_requests(id) on delete cascade,
  old_status public.request_status,
  new_status public.request_status not null,
  changed_by uuid references public.profiles(id),
  note text,
  created_at timestamptz not null default now()
);
create index if not exists idx_job_status_history_request on public.job_status_history(request_id,created_at);

create table if not exists public.notification_preferences (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  in_app boolean not null default true,
  email_transactional boolean not null default true,
  sms_critical boolean not null default false,
  marketing_email boolean not null default false,
  marketing_sms boolean not null default false,
  updated_at timestamptz not null default now()
);

create table if not exists public.integration_events (
  id bigserial primary key,
  provider text not null,
  event_type text not null,
  entity_type text,
  entity_id uuid,
  status text not null default 'pending' check(status in ('pending','sent','confirmed','failed','ignored')),
  external_id text,
  payload jsonb not null default '{}'::jsonb,
  error_text text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.provider_verification_events (
  id bigserial primary key,
  provider_id uuid not null references public.service_providers(id) on delete cascade,
  old_status text,
  new_status text not null,
  changed_by uuid references public.profiles(id),
  note text,
  created_at timestamptz not null default now()
);

create or replace function public.log_request_status_change() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if new.status is distinct from old.status then
    insert into public.job_status_history(request_id,old_status,new_status,changed_by)
    values(new.id,old.status,new.status,auth.uid());
  end if;
  return new;
end $$;
drop trigger if exists trg_request_status_history on public.repair_requests;
create trigger trg_request_status_history after update of status on public.repair_requests
for each row execute function public.log_request_status_change();

-- Notification triggers for new matches/quotes already exist in migration 001.
-- Override message notification below so only the accepted provider receives customer/provider conversation notifications.

-- RLS additions
alter table public.legal_consents enable row level security;
alter table public.job_status_history enable row level security;
alter table public.notification_preferences enable row level security;
alter table public.integration_events enable row level security;
alter table public.provider_verification_events enable row level security;

create policy "consents own or admin" on public.legal_consents for select using (user_id=auth.uid() or public.is_admin());
create policy "consents own insert" on public.legal_consents for insert with check (user_id=auth.uid());
create policy "history visible to request parties" on public.job_status_history for select using (public.can_view_request(request_id));
create policy "prefs own select" on public.notification_preferences for select using (user_id=auth.uid() or public.is_admin());
create policy "prefs own insert" on public.notification_preferences for insert with check (user_id=auth.uid());
create policy "prefs own update" on public.notification_preferences for update using (user_id=auth.uid()) with check (user_id=auth.uid());
create policy "integration admin only" on public.integration_events for select using (public.is_admin());
create policy "verification admin only" on public.provider_verification_events for select using (public.is_admin());

-- Prevent direct client writes to internal operational tables.
revoke insert,update,delete on public.integration_events from authenticated;
revoke insert,update,delete on public.provider_verification_events from authenticated;
revoke insert,update,delete on public.job_status_history from authenticated;

create or replace function public.record_terms(p_type text,p_version text,p_granted boolean default true)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if p_type not in ('privacy_notice_seen','terms_accepted','provider_terms_accepted','marketing_email','marketing_sms','international_transfer_consent') then raise exception 'invalid consent type'; end if;
  insert into public.legal_consents(user_id,consent_type,version,granted)
  values(auth.uid(),p_type,p_version,p_granted);
end $$;

grant execute on function public.record_terms(text,text,boolean) to authenticated;

-- Replace signup trigger to preserve legal notice/terms evidence even when email confirmation is enabled.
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
    values(new.id,case when r='provider' then 'provider_terms_accepted' else 'terms_accepted' end,new.raw_user_meta_data->>'terms_version',true,'signup');
  end if;
  return new;
end $$;


create or replace function public.notify_new_message() returns trigger language plpgsql security definer set search_path=public as $$
declare uid uuid; accepted_provider uuid;
begin
  select r.created_by,r.accepted_provider_id into uid,accepted_provider from public.repair_requests r where r.id=new.request_id;
  if uid is not null and uid<>new.sender_id then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(uid,'message','Yeni mesaj','Servis talebinizde yeni mesaj var.','repair_request',new.request_id);
  end if;
  if accepted_provider is not null then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'message','Yeni mesaj','Müşteriden/servisten yeni mesaj var.','repair_request',new.request_id
    from public.service_providers sp join public.company_members cm on cm.company_id=sp.company_id
    where sp.id=accepted_provider and cm.user_id<>new.sender_id;
  end if;
  return new;
end $$;

drop trigger if exists trg_notify_message on public.messages;
create trigger trg_notify_message after insert on public.messages for each row execute function public.notify_new_message();

create or replace function public.notify_request_status_change() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.status is distinct from old.status then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'status','İş durumu güncellendi','Yeni durum: '||new.status::text,'repair_request',new.id
    from public.company_members cm where cm.company_id=new.company_id;
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_request_status on public.repair_requests;
create trigger trg_notify_request_status after update of status on public.repair_requests
for each row execute function public.notify_request_status_change();
