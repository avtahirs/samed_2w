begin;

-- Subscription lifecycle history: current account state is not enough for daily/monthly reporting.
create table if not exists public.billing_subscription_events(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  event_type text not null check(event_type in ('baseline','subscription_started','plan_changed','status_changed','seat_changed')),
  plan_code text not null check(plan_code in ('early_access','business_access','unlimited_digital')),
  status text not null check(status in ('active','paused','cancelled')),
  seats integer not null check(seats between 1 and 10000),
  previous_plan_code text,
  previous_status text,
  previous_seats integer,
  occurred_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);
create index if not exists billing_subscription_events_company_idx
  on public.billing_subscription_events(company_id,occurred_at desc);
create index if not exists billing_subscription_events_time_idx
  on public.billing_subscription_events(occurred_at desc);

-- Realized WEONDU revenue ledger. Do not infer cash revenue merely from an active plan.
create table if not exists public.platform_revenue_events(
  id uuid primary key default gen_random_uuid(),
  company_id uuid references public.companies(id) on delete set null,
  user_id uuid references public.profiles(id) on delete set null,
  revenue_type text not null check(revenue_type in ('subscription','credit_purchase','platform_fee','refund','advertising','service','partnership','other')),
  amount numeric(18,2) not null check(amount<>0),
  currency text not null default 'USD' check(currency ~ '^[A-Z]{3}$'),
  credits integer check(credits is null or credits>0),
  description text check(description is null or char_length(description)<=1000),
  reference_type text,
  reference_id text,
  recorded_by uuid references public.profiles(id),
  occurred_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists platform_revenue_events_time_idx
  on public.platform_revenue_events(occurred_at desc);
create index if not exists platform_revenue_events_company_idx
  on public.platform_revenue_events(company_id,occurred_at desc);
create unique index if not exists platform_revenue_events_reference_uq
  on public.platform_revenue_events(revenue_type,reference_type,reference_id)
  where reference_type is not null and reference_id is not null;

alter table public.billing_subscription_events enable row level security;
alter table public.platform_revenue_events enable row level security;

revoke all on public.billing_subscription_events,public.platform_revenue_events from anon,authenticated;
grant select on public.billing_subscription_events,public.platform_revenue_events to authenticated;

drop policy if exists billing_subscription_events_admin_read on public.billing_subscription_events;
create policy billing_subscription_events_admin_read on public.billing_subscription_events
for select to authenticated using(public.is_admin());

drop policy if exists platform_revenue_events_admin_read on public.platform_revenue_events;
create policy platform_revenue_events_admin_read on public.platform_revenue_events
for select to authenticated using(public.is_admin());

-- Purchased Credit must be distinguishable from a free grant or correction.
alter table public.company_credit_ledger drop constraint if exists company_credit_ledger_reason_code_check;
alter table public.company_credit_ledger add constraint company_credit_ledger_reason_code_check
  check(reason_code in ('usage','grant','purchase','adjustment','refund'));

create or replace function public.log_company_billing_account_event()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare event_value text;
begin
  if tg_op='INSERT' then
    event_value:='subscription_started';
  elsif old.plan_code is distinct from new.plan_code then
    event_value:='plan_changed';
  elsif old.status is distinct from new.status then
    event_value:='status_changed';
  elsif old.seats is distinct from new.seats then
    event_value:='seat_changed';
  else
    return new;
  end if;

  insert into public.billing_subscription_events(
    company_id,actor_user_id,event_type,plan_code,status,seats,
    previous_plan_code,previous_status,previous_seats,occurred_at
  ) values(
    new.company_id,coalesce(new.updated_by,auth.uid()),event_value,new.plan_code,new.status,new.seats,
    case when tg_op='UPDATE' then old.plan_code else null end,
    case when tg_op='UPDATE' then old.status else null end,
    case when tg_op='UPDATE' then old.seats else null end,
    coalesce(new.updated_at,clock_timestamp())
  );
  return new;
end $$;

drop trigger if exists trg_company_billing_account_event on public.company_billing_accounts;
create trigger trg_company_billing_account_event
after insert or update of plan_code,status,seats
on public.company_billing_accounts
for each row execute function public.log_company_billing_account_event();

-- Baseline current accounts once; later changes are captured by the trigger.
insert into public.billing_subscription_events(
  company_id,actor_user_id,event_type,plan_code,status,seats,occurred_at,metadata
)
select a.company_id,a.updated_by,'baseline',a.plan_code,a.status,a.seats,a.updated_at,jsonb_build_object('source','migration_baseline')
from public.company_billing_accounts a
where not exists(
  select 1 from public.billing_subscription_events e
  where e.company_id=a.company_id and e.event_type='baseline'
);

create or replace function public.sync_transaction_platform_revenue()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare payer_company uuid;
begin
  if new.request_id is not null then
    select r.company_id into payer_company from public.repair_requests r where r.id=new.request_id;
  end if;

  if new.status='paid' and coalesce(new.platform_fee,0)>0 then
    insert into public.platform_revenue_events(
      company_id,revenue_type,amount,currency,description,reference_type,reference_id,occurred_at
    ) values(
      payer_company,'platform_fee',new.platform_fee,coalesce(new.currency,'USD'),
      'Servis işlemi platform geliri','transaction',new.id::text,coalesce(new.created_at,clock_timestamp())
    )
    on conflict(revenue_type,reference_type,reference_id) where reference_type is not null and reference_id is not null
    do update set amount=excluded.amount,currency=excluded.currency,company_id=excluded.company_id;
  end if;

  if new.status='refunded'
     and (tg_op='INSERT' or old.status is distinct from 'refunded')
     and coalesce(new.platform_fee,0)>0
  then
    insert into public.platform_revenue_events(
      company_id,revenue_type,amount,currency,description,reference_type,reference_id,occurred_at
    ) values(
      payer_company,'refund',-new.platform_fee,coalesce(new.currency,'USD'),
      'Servis işlemi platform gelir iadesi','transaction_refund',new.id::text,clock_timestamp()
    )
    on conflict(revenue_type,reference_type,reference_id) where reference_type is not null and reference_id is not null
    do nothing;
  end if;

  return new;
end $$;

drop trigger if exists trg_sync_transaction_platform_revenue on public.transactions;
create trigger trg_sync_transaction_platform_revenue
after insert or update of status,platform_fee,currency
on public.transactions
for each row execute function public.sync_transaction_platform_revenue();

create or replace function public.admin_record_subscription_payment(
  p_company uuid,
  p_plan text,
  p_period text,
  p_seats integer,
  p_amount numeric,
  p_currency text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  revenue_id uuid;
  period_start timestamptz:=clock_timestamp();
  period_end timestamptz;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_plan not in ('business_access','unlimited_digital')
     or p_period not in ('monthly','yearly')
     or p_seats not between 1 and 10000
     or p_amount<=0 or p_amount>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$'
     or char_length(trim(coalesce(p_note,'')))>1000
  then raise exception 'invalid subscription payment'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active)
  then raise exception 'company not available'; end if;

  period_end:=case when p_period='monthly' then period_start+interval '1 month' else period_start+interval '1 year' end;

  insert into public.company_billing_accounts(
    company_id,plan_code,status,seats,current_period_start,current_period_end,updated_by,updated_at
  ) values(
    p_company,p_plan,'active',p_seats,period_start,period_end,auth.uid(),clock_timestamp()
  )
  on conflict(company_id) do update set
    plan_code=excluded.plan_code,status='active',seats=excluded.seats,
    current_period_start=excluded.current_period_start,current_period_end=excluded.current_period_end,
    updated_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.platform_revenue_events(
    company_id,revenue_type,amount,currency,description,recorded_by,occurred_at
  ) values(
    p_company,'subscription',p_amount,upper(trim(p_currency)),
    nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'subscription_payment_recorded','company',p_company,jsonb_build_object(
    'revenue_id',revenue_id,'plan',p_plan,'period',p_period,'seats',p_seats,
    'amount',p_amount,'currency',upper(trim(p_currency))
  ));

  return revenue_id;
end $$;

create or replace function public.admin_record_credit_purchase(
  p_company uuid,
  p_credits integer,
  p_amount numeric,
  p_currency text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  balance_value integer;
  revenue_id uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_credits<=0 or p_credits>10000000
     or p_amount<=0 or p_amount>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$'
     or char_length(trim(coalesce(p_note,'')))>1000
  then raise exception 'invalid credit purchase'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active)
  then raise exception 'company not available'; end if;

  insert into public.company_credit_wallets(company_id,balance_credits)
  values(p_company,0)
  on conflict(company_id) do nothing;

  update public.company_credit_wallets
  set balance_credits=balance_credits+p_credits,updated_at=clock_timestamp()
  where company_id=p_company
  returning balance_credits into balance_value;

  insert into public.company_credit_ledger(
    company_id,actor_user_id,delta_credits,balance_after,reason_code,note
  ) values(
    p_company,auth.uid(),p_credits,balance_value,'purchase',nullif(trim(coalesce(p_note,'')),'')
  );

  insert into public.platform_revenue_events(
    company_id,revenue_type,amount,currency,credits,description,recorded_by,occurred_at
  ) values(
    p_company,'credit_purchase',p_amount,upper(trim(p_currency)),p_credits,
    nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'credit_purchase_recorded','company',p_company,jsonb_build_object(
    'revenue_id',revenue_id,'credits',p_credits,'amount',p_amount,
    'currency',upper(trim(p_currency)),'balance_after',balance_value
  ));

  return revenue_id;
end $$;

create or replace function public.admin_record_other_revenue(
  p_company uuid,
  p_type text,
  p_amount numeric,
  p_currency text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare revenue_id uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_type not in ('advertising','service','partnership','other')
     or p_amount=0 or abs(p_amount)>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$'
     or char_length(trim(coalesce(p_note,''))) not between 3 and 1000
  then raise exception 'invalid revenue event'; end if;
  if p_company is not null and not exists(select 1 from public.companies where id=p_company)
  then raise exception 'company not available'; end if;

  insert into public.platform_revenue_events(
    company_id,revenue_type,amount,currency,description,recorded_by,occurred_at
  ) values(
    p_company,p_type,p_amount,upper(trim(p_currency)),trim(p_note),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'other_revenue_recorded','platform_revenue',revenue_id,jsonb_build_object(
    'company_id',p_company,'type',p_type,'amount',p_amount,'currency',upper(trim(p_currency))
  ));

  return revenue_id;
end $$;

create or replace function public.admin_reporting_snapshot(p_period text)
returns jsonb
language plpgsql stable security definer
set search_path=public
as $$
declare
  period_start timestamptz;
  period_end timestamptz;
  result_value jsonb;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_period not in ('day','month') then raise exception 'invalid report period'; end if;

  if p_period='day' then
    period_start:=date_trunc('day',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
    period_end:=period_start+interval '1 day';
  else
    period_start:=date_trunc('month',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
    period_end:=period_start+interval '1 month';
  end if;

  select jsonb_build_object(
    'period',p_period,
    'period_start',period_start,
    'period_end',period_end,
    'new_users',(select count(*) from public.profiles where created_at>=period_start and created_at<period_end),
    'new_companies',(select count(*) from public.companies where created_at>=period_start and created_at<period_end),
    'subscription_events',(select count(*) from public.billing_subscription_events where occurred_at>=period_start and occurred_at<period_end and event_type<>'baseline' and plan_code<>'early_access'),
    'active_paid_subscriptions',(select count(*) from public.company_billing_accounts where status='active' and plan_code in ('business_access','unlimited_digital')),
    'credits_purchased',coalesce((select sum(delta_credits) from public.company_credit_ledger where created_at>=period_start and created_at<period_end and reason_code='purchase' and delta_credits>0),0),
    'credits_granted',coalesce((select sum(delta_credits) from public.company_credit_ledger where created_at>=period_start and created_at<period_end and reason_code in ('grant','adjustment') and delta_credits>0),0),
    'credits_spent',coalesce((select sum(charged_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'nominal_credits',coalesce((select sum(nominal_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'usage_events',(select count(*) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),
    'revenue_events',(select count(*) from public.platform_revenue_events where occurred_at>=period_start and occurred_at<period_end),
    'revenue_by_currency',coalesce((
      select jsonb_agg(jsonb_build_object('currency',currency,'amount',amount) order by currency)
      from (
        select currency,round(sum(amount),2) amount
        from public.platform_revenue_events
        where occurred_at>=period_start and occurred_at<period_end
        group by currency
      ) x
    ),'[]'::jsonb),
    'revenue_by_type',coalesce((
      select jsonb_agg(jsonb_build_object('type',revenue_type,'currency',currency,'amount',amount) order by revenue_type,currency)
      from (
        select revenue_type,currency,round(sum(amount),2) amount
        from public.platform_revenue_events
        where occurred_at>=period_start and occurred_at<period_end
        group by revenue_type,currency
      ) x
    ),'[]'::jsonb)
  ) into result_value;

  return result_value;
end $$;

revoke execute on function public.admin_record_subscription_payment(uuid,text,text,integer,numeric,text,text),
  public.admin_record_credit_purchase(uuid,integer,numeric,text,text),
  public.admin_record_other_revenue(uuid,text,numeric,text,text),
  public.admin_reporting_snapshot(text)
from public,anon,authenticated;

grant execute on function public.admin_record_subscription_payment(uuid,text,text,integer,numeric,text,text),
  public.admin_record_credit_purchase(uuid,integer,numeric,text,text),
  public.admin_record_other_revenue(uuid,text,numeric,text,text),
  public.admin_reporting_snapshot(text)
to authenticated;

commit;
