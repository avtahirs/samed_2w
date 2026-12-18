begin;

-- WEONDU Faz 1 — Commercial pricing / Credit metering engine.
-- Global mode starts in EARLY ACCESS: nominal Credit usage is measured, charged Credit is 0.
-- Commercial charging cannot occur until an admin explicitly changes global mode and activates a company plan.

alter table public.company_permissions drop constraint if exists company_permission_group;
alter table public.company_permissions
  add constraint company_permission_group
  check(group_code in ('company','trade','transaction','approval','compliance','finance','work','billing'));

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('billing.view','Ücretlendirme ve Credit Gör','Şirket planını, Credit bakiyesini ve kullanım kayıtlarını görebilir.','billing',220),
  ('billing.manage','Ücretlendirme Yönet','Şirket içi ücretlendirme yönetimi için yetkilidir; platform plan/bakiye değişiklikleri yine WEONDU yönetimine aittir.','billing',230)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','billing.view'),('manager','billing.manage'),
  ('finance','billing.view'),('finance','billing.manage'),
  ('budget_owner','billing.view'),
  ('final_authority','billing.view'),('final_authority','billing.manage')
on conflict do nothing;

create table if not exists public.billing_settings(
  id smallint primary key default 1 check(id=1),
  mode text not null default 'early_access' check(mode in ('early_access','commercial')),
  credit_usd numeric(12,4) not null default 1 check(credit_usd>0),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);

insert into public.billing_settings(id,mode,credit_usd)
values(1,'early_access',1)
on conflict(id) do nothing;

create table if not exists public.billing_action_catalog(
  action_code text primary key,
  label text not null,
  module_code text not null,
  base_credits integer not null check(base_credits>=0 and base_credits<=10000),
  included_in_unlimited boolean not null default true,
  description text not null,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

insert into public.billing_action_catalog(
  action_code,label,module_code,base_credits,included_in_unlimited,description,sort_order
) values
  ('market.post.publish','Standart ticari ilan / talep yayınlama','trade',10,true,'Yapılandırılmış standart ticari ilan veya talep yayını.',10),
  ('market.property.publish','Ticari gayrimenkul yayını','trade',25,true,'Zorunlu kimlik ve yetki kapılı ticari gayrimenkul yayını.',20),
  ('sourcing.project.create','Tedarik Projesi başlatma','sourcing',25,true,'Kısa liste ve kayıtlı arama içeren yeni sourcing projesi.',30),
  ('saved.search.create','Akıllı kayıtlı arama','discover',5,true,'Yeni kayıtlı arama ve fırsat alarmı.',40),
  ('market.joint_offer.publish','Ortak teklif yayınlama','trade',20,true,'Kurumsal onay sonrası ortak teklifin yayına alınması.',50),
  ('market.bafo.request','BAFO turu başlatma','trade',15,true,'Best and Final Offer turu başlatılması.',60),
  ('connect.session.request','Connect görüşmesi talebi','connect',10,true,'İş bağlamına bağlı yeni Connect görüşmesi talebi.',70),
  ('transaction.room.open','İşlem Odası açılışı','transaction',40,true,'Kabul sonrası iki taraflı İşlem Odası Lite açılışı.',80),
  ('work.job.publish','Work iş ilanı yayınlama','work',20,true,'Şirket adına yeni WEONDU Work ilanı yayını.',90)
on conflict(action_code) do update set
  label=excluded.label,module_code=excluded.module_code,base_credits=excluded.base_credits,
  included_in_unlimited=excluded.included_in_unlimited,description=excluded.description,
  sort_order=excluded.sort_order,updated_at=clock_timestamp();

create table if not exists public.company_billing_accounts(
  company_id uuid primary key references public.companies(id) on delete cascade,
  plan_code text not null check(plan_code in ('early_access','business_access','unlimited_digital')),
  status text not null default 'active' check(status in ('active','paused','cancelled')),
  seats integer not null default 1 check(seats between 1 and 10000),
  current_period_start timestamptz,
  current_period_end timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id),
  constraint company_billing_period_valid check(
    current_period_end is null or current_period_start is null or current_period_end>current_period_start
  )
);

create table if not exists public.company_credit_wallets(
  company_id uuid primary key references public.companies(id) on delete cascade,
  balance_credits integer not null default 0 check(balance_credits>=0),
  updated_at timestamptz not null default now()
);

create table if not exists public.company_credit_usage_events(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  action_code text not null references public.billing_action_catalog(action_code),
  nominal_credits integer not null check(nominal_credits>=0),
  charged_credits integer not null check(charged_credits>=0),
  billing_mode text not null check(billing_mode in ('early_access','commercial')),
  plan_code text not null,
  charge_reason text not null,
  reference_type text not null,
  reference_id text not null,
  idempotency_key text not null unique,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists company_credit_usage_company_idx
  on public.company_credit_usage_events(company_id,created_at desc);
create index if not exists company_credit_usage_action_idx
  on public.company_credit_usage_events(action_code,created_at desc);

create table if not exists public.company_credit_ledger(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  delta_credits integer not null check(delta_credits<>0),
  balance_after integer not null check(balance_after>=0),
  reason_code text not null check(reason_code in ('usage','grant','adjustment','refund')),
  usage_event_id uuid references public.company_credit_usage_events(id) on delete set null,
  note text,
  created_at timestamptz not null default now()
);

create index if not exists company_credit_ledger_company_idx
  on public.company_credit_ledger(company_id,created_at desc);

alter table public.billing_settings enable row level security;
alter table public.billing_action_catalog enable row level security;
alter table public.company_billing_accounts enable row level security;
alter table public.company_credit_wallets enable row level security;
alter table public.company_credit_usage_events enable row level security;
alter table public.company_credit_ledger enable row level security;

revoke all on public.billing_settings,public.billing_action_catalog,public.company_billing_accounts,
  public.company_credit_wallets,public.company_credit_usage_events,public.company_credit_ledger
from anon,authenticated;

grant select on public.billing_action_catalog to anon,authenticated;
grant select on public.company_billing_accounts,public.company_credit_wallets,
  public.company_credit_usage_events,public.company_credit_ledger
to authenticated;

drop policy if exists billing_action_catalog_public_read on public.billing_action_catalog;
create policy billing_action_catalog_public_read on public.billing_action_catalog
for select using(is_active);

drop policy if exists company_billing_accounts_read on public.company_billing_accounts;
create policy company_billing_accounts_read on public.company_billing_accounts
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('billing.view')
  )
);

drop policy if exists company_credit_wallets_read on public.company_credit_wallets;
create policy company_credit_wallets_read on public.company_credit_wallets
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('billing.view')
  )
);

drop policy if exists company_credit_usage_read on public.company_credit_usage_events;
create policy company_credit_usage_read on public.company_credit_usage_events
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('billing.view')
  )
);

drop policy if exists company_credit_ledger_read on public.company_credit_ledger;
create policy company_credit_ledger_read on public.company_credit_ledger
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('billing.view')
  )
);

create or replace function public.current_company_billing_snapshot()
returns table(
  company_id uuid,
  billing_mode text,
  plan_code text,
  plan_status text,
  seats integer,
  balance_credits integer,
  usage_events_30d integer,
  nominal_credits_30d integer,
  charged_credits_30d integer,
  credit_usd numeric
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  c uuid;
  s public.billing_settings;
  a public.company_billing_accounts;
  balance_value integer;
  usage_count integer;
  nominal_value integer;
  charged_value integer;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  if not public.is_admin() and not public.current_company_has_permission('billing.view')
  then raise exception 'billing.view permission required'; end if;

  select * into s from public.billing_settings where id=1;
  select * into a from public.company_billing_accounts where company_id=c;
  select coalesce(w.balance_credits,0) into balance_value
  from (select c as company_id) z
  left join public.company_credit_wallets w on w.company_id=z.company_id;

  select count(*)::integer,
         coalesce(sum(u.nominal_credits),0)::integer,
         coalesce(sum(u.charged_credits),0)::integer
  into usage_count,nominal_value,charged_value
  from public.company_credit_usage_events u
  where u.company_id=c and u.created_at>=clock_timestamp()-interval '30 days';

  return query select
    c,
    coalesce(s.mode,'early_access'),
    coalesce(a.plan_code,case when coalesce(s.mode,'early_access')='early_access' then 'early_access' else 'unconfigured' end),
    coalesce(a.status,case when coalesce(s.mode,'early_access')='early_access' then 'active' else 'unconfigured' end),
    coalesce(a.seats,1),
    coalesce(balance_value,0),
    coalesce(usage_count,0),
    coalesce(nominal_value,0),
    coalesce(charged_value,0),
    coalesce(s.credit_usd,1);
end $$;

create or replace function public.credit_action_quote(p_company uuid,p_action text)
returns table(
  action_code text,
  label text,
  nominal_credits integer,
  charged_credits integer,
  billing_mode text,
  plan_code text,
  charge_reason text,
  balance_credits integer
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  s public.billing_settings;
  a public.company_billing_accounts;
  cat public.billing_action_catalog;
  balance_value integer:=0;
  charge_value integer:=0;
  reason_value text;
  plan_value text;
begin
  if p_company is null or p_company<>public.current_company_id()
     or not (
       public.is_admin()
       or public.current_company_has_permission('billing.view')
       or public.current_company_has_permission('trade.post_create')
       or public.current_company_has_permission('transaction.operate')
       or public.current_company_has_permission('work.job_publish')
     )
  then raise exception 'not authorized'; end if;

  select * into s from public.billing_settings where id=1;
  select * into cat from public.billing_action_catalog where action_code=p_action and is_active;
  if cat.action_code is null then raise exception 'unknown credit action'; end if;

  select * into a from public.company_billing_accounts where company_id=p_company;
  select coalesce(w.balance_credits,0) into balance_value
  from (select p_company as company_id) z
  left join public.company_credit_wallets w on w.company_id=z.company_id;

  plan_value:=coalesce(a.plan_code,case when coalesce(s.mode,'early_access')='early_access' then 'early_access' else 'unconfigured' end);

  if coalesce(s.mode,'early_access')='early_access' then
    charge_value:=0; reason_value:='early_access_free';
  elsif a.company_id is null or a.status<>'active' then
    charge_value:=cat.base_credits; reason_value:='billing_plan_required';
  elsif a.plan_code='unlimited_digital' and cat.included_in_unlimited then
    charge_value:=0; reason_value:='included_in_unlimited';
  else
    charge_value:=cat.base_credits; reason_value:='credit_charge';
  end if;

  return query select
    cat.action_code,cat.label,cat.base_credits,charge_value,
    coalesce(s.mode,'early_access'),plan_value,reason_value,balance_value;
end $$;

create or replace function public.consume_company_credits(
  p_company uuid,
  p_actor uuid,
  p_action text,
  p_reference_type text,
  p_reference_id text,
  p_idempotency_key text,
  p_metadata jsonb default '{}'::jsonb
) returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  s public.billing_settings;
  a public.company_billing_accounts;
  cat public.billing_action_catalog;
  existing public.company_credit_usage_events;
  charge_value integer:=0;
  reason_value text;
  plan_value text;
  balance_value integer:=0;
  usage_id uuid;
begin
  if p_company is null or p_action is null or p_reference_type is null
     or p_reference_id is null or p_idempotency_key is null
  then raise exception 'invalid credit usage'; end if;

  select * into s from public.billing_settings where id=1 for update;

  -- Metering must never change Faz 1 behaviour while Early Access is active.
  -- Membership becomes a charging gate only when commercial billing is explicitly enabled.
  if coalesce(s.mode,'early_access')='commercial'
     and p_actor is not null
     and not public.is_admin()
     and not exists(
       select 1 from public.company_members cm
       join public.profiles p on p.id=cm.user_id and p.is_active
       where cm.company_id=p_company and cm.user_id=p_actor
     )
  then raise exception 'credit actor is not an active company member'; end if;

  select * into existing
  from public.company_credit_usage_events
  where idempotency_key=p_idempotency_key;
  if existing.id is not null then return existing.charged_credits; end if;

  select * into cat from public.billing_action_catalog where action_code=p_action and is_active;
  if cat.action_code is null then raise exception 'unknown credit action'; end if;

  select * into a from public.company_billing_accounts where company_id=p_company;

  if coalesce(s.mode,'early_access')='early_access' then
    charge_value:=0;
    reason_value:='early_access_free';
    plan_value:=coalesce(a.plan_code,'early_access');
  elsif a.company_id is null or a.status<>'active' then
    raise exception 'active billing plan required';
  elsif a.plan_code='unlimited_digital' and cat.included_in_unlimited then
    charge_value:=0;
    reason_value:='included_in_unlimited';
    plan_value:=a.plan_code;
  else
    charge_value:=cat.base_credits;
    reason_value:='credit_charge';
    plan_value:=a.plan_code;
  end if;

  if charge_value>0 then
    insert into public.company_credit_wallets(company_id,balance_credits)
    values(p_company,0)
    on conflict(company_id) do nothing;

    update public.company_credit_wallets
    set balance_credits=balance_credits-charge_value,updated_at=clock_timestamp()
    where company_id=p_company and balance_credits>=charge_value
    returning balance_credits into balance_value;

    if not found then raise exception 'insufficient WEONDU Credit'; end if;
  else
    select coalesce(w.balance_credits,0) into balance_value
    from (select p_company as company_id) z
    left join public.company_credit_wallets w on w.company_id=z.company_id;
  end if;

  insert into public.company_credit_usage_events(
    company_id,actor_user_id,action_code,nominal_credits,charged_credits,
    billing_mode,plan_code,charge_reason,reference_type,reference_id,idempotency_key,metadata
  ) values(
    p_company,p_actor,p_action,cat.base_credits,charge_value,
    coalesce(s.mode,'early_access'),plan_value,reason_value,
    p_reference_type,p_reference_id,p_idempotency_key,coalesce(p_metadata,'{}'::jsonb)
  )
  returning id into usage_id;

  if charge_value>0 then
    insert into public.company_credit_ledger(
      company_id,actor_user_id,delta_credits,balance_after,reason_code,usage_event_id,note
    ) values(
      p_company,p_actor,-charge_value,balance_value,'usage',usage_id,cat.label
    );
  end if;

  return charge_value;
end $$;

create or replace function public.admin_set_billing_mode(p_mode text)
returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_mode not in ('early_access','commercial') then raise exception 'invalid billing mode'; end if;
  update public.billing_settings
  set mode=p_mode,updated_at=clock_timestamp(),updated_by=auth.uid()
  where id=1;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'billing_mode_changed','billing_settings',null,jsonb_build_object('mode',p_mode));
end $$;

create or replace function public.admin_set_company_billing_plan(
  p_company uuid,p_plan text,p_status text,p_seats integer
) returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_plan not in ('early_access','business_access','unlimited_digital')
     or p_status not in ('active','paused','cancelled')
     or p_seats not between 1 and 10000
  then raise exception 'invalid billing plan'; end if;

  insert into public.company_billing_accounts(company_id,plan_code,status,seats,updated_by,updated_at)
  values(p_company,p_plan,p_status,p_seats,auth.uid(),clock_timestamp())
  on conflict(company_id) do update set
    plan_code=excluded.plan_code,status=excluded.status,seats=excluded.seats,
    updated_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_billing_plan_changed','company',p_company,
    jsonb_build_object('plan_code',p_plan,'status',p_status,'seats',p_seats));
end $$;

create or replace function public.admin_adjust_company_credits(
  p_company uuid,p_delta integer,p_reason text
) returns integer
language plpgsql security definer
set search_path=public
as $$
declare balance_value integer;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_delta=0 or abs(p_delta)>10000000 or char_length(trim(coalesce(p_reason,''))) not between 3 and 500
  then raise exception 'invalid credit adjustment'; end if;

  insert into public.company_credit_wallets(company_id,balance_credits)
  values(p_company,0)
  on conflict(company_id) do nothing;

  update public.company_credit_wallets
  set balance_credits=balance_credits+p_delta,updated_at=clock_timestamp()
  where company_id=p_company and balance_credits+p_delta>=0
  returning balance_credits into balance_value;

  if not found then raise exception 'credit balance cannot become negative'; end if;

  insert into public.company_credit_ledger(
    company_id,actor_user_id,delta_credits,balance_after,reason_code,note
  ) values(
    p_company,auth.uid(),p_delta,balance_value,
    case when p_delta>0 then 'grant' else 'adjustment' end,trim(p_reason)
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_credit_adjusted','company',p_company,
    jsonb_build_object('delta_credits',p_delta,'balance_after',balance_value,'reason',trim(p_reason)));

  return balance_value;
end $$;

create or replace function public.meter_market_post_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null then
    perform public.consume_company_credits(
      new.company_id,new.created_by,
      case when new.presentation_type='property' then 'market.property.publish' else 'market.post.publish' end,
      'market_post',new.id::text,
      'market_post:'||new.id::text,
      jsonb_build_object('presentation_type',new.presentation_type,'kind',new.kind)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_market_post_credit on public.market_posts;
create trigger trg_meter_market_post_credit
before insert on public.market_posts
for each row execute function public.meter_market_post_credit();

create or replace function public.meter_sourcing_project_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null then
    perform public.consume_company_credits(
      new.company_id,new.created_by,'sourcing.project.create',
      'sourcing_project',new.id::text,'sourcing_project:'||new.id::text,
      jsonb_build_object('target_kind',new.target_kind)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_sourcing_project_credit on public.sourcing_projects;
create trigger trg_meter_sourcing_project_credit
before insert on public.sourcing_projects
for each row execute function public.meter_sourcing_project_credit();

create or replace function public.meter_saved_search_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null and new.is_active then
    perform public.consume_company_credits(
      new.company_id,new.created_by,'saved.search.create',
      'saved_search',new.id::text,'saved_search:'||new.id::text,
      jsonb_build_object('filter_type',new.filter_type,'alert_frequency',new.alert_frequency)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_saved_search_credit on public.saved_searches;
create trigger trg_meter_saved_search_credit
before insert on public.saved_searches
for each row execute function public.meter_saved_search_credit();

create or replace function public.meter_connect_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null then
    perform public.consume_company_credits(
      new.requester_company_id,new.requested_by,'connect.session.request',
      'connect_session',new.id::text,'connect_session:'||new.id::text,
      jsonb_build_object('context_type',new.context_type)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_connect_credit on public.connect_sessions;
create trigger trg_meter_connect_credit
before insert on public.connect_sessions
for each row execute function public.meter_connect_credit();

create or replace function public.meter_work_job_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null then
    perform public.consume_company_credits(
      new.company_id,new.created_by,'work.job.publish',
      'job_posting',new.id::text,'job_posting:'||new.id::text,
      jsonb_build_object('category',new.category,'employment_type',new.employment_type)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_work_job_credit on public.job_postings;
create trigger trg_meter_work_job_credit
before insert on public.job_postings
for each row execute function public.meter_work_job_credit();

create or replace function public.meter_bafo_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  if auth.uid() is not null then
    select p.company_id into c from public.market_posts p where p.id=new.post_id;
    if c is not null then
      perform public.consume_company_credits(
        c,new.requested_by,'market.bafo.request',
        'market_bafo_request',new.response_id::text,'market_bafo:'||new.response_id::text,
        jsonb_build_object('post_id',new.post_id,'deadline',new.deadline)
      );
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_bafo_credit on public.market_bafo_requests;
create trigger trg_meter_bafo_credit
before insert on public.market_bafo_requests
for each row execute function public.meter_bafo_credit();

create or replace function public.meter_joint_offer_publish_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null
     and new.status='published'
     and old.status is distinct from new.status
  then
    perform public.consume_company_credits(
      new.company_id,coalesce(new.published_by,auth.uid()),'market.joint_offer.publish',
      'market_joint_offer',new.id::text,'market_joint_offer_publish:'||new.id::text,
      jsonb_build_object('revision',new.revision,'phase',new.phase)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_joint_offer_publish_credit on public.market_joint_offer_drafts;
create trigger trg_meter_joint_offer_publish_credit
before update of status on public.market_joint_offer_drafts
for each row execute function public.meter_joint_offer_publish_credit();

create or replace function public.meter_transaction_room_credit()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null then
    perform public.consume_company_credits(
      new.owner_company_id,auth.uid(),'transaction.room.open',
      'transaction_room',new.operation_id::text,'transaction_room:'||new.operation_id::text,
      jsonb_build_object('module_code',new.module_code)
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_meter_transaction_room_credit on public.transaction_rooms;
create trigger trg_meter_transaction_room_credit
before insert on public.transaction_rooms
for each row execute function public.meter_transaction_room_credit();

revoke execute on function
  public.consume_company_credits(uuid,uuid,text,text,text,text,jsonb),
  public.meter_market_post_credit(),
  public.meter_sourcing_project_credit(),
  public.meter_saved_search_credit(),
  public.meter_connect_credit(),
  public.meter_work_job_credit(),
  public.meter_bafo_credit(),
  public.meter_joint_offer_publish_credit(),
  public.meter_transaction_room_credit()
from public,anon,authenticated;

revoke execute on function
  public.current_company_billing_snapshot(),
  public.credit_action_quote(uuid,text)
from public,anon;
grant execute on function
  public.current_company_billing_snapshot(),
  public.credit_action_quote(uuid,text)
to authenticated;

revoke execute on function
  public.admin_set_billing_mode(text),
  public.admin_set_company_billing_plan(uuid,text,text,integer),
  public.admin_adjust_company_credits(uuid,integer,text)
from public,anon,authenticated;
grant execute on function
  public.admin_set_billing_mode(text),
  public.admin_set_company_billing_plan(uuid,text,text,integer),
  public.admin_adjust_company_credits(uuid,integer,text)
to authenticated;

commit;
