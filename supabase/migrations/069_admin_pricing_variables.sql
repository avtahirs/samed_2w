begin;

alter table public.billing_settings
  add column if not exists business_monthly_usd numeric(12,2) not null default 29,
  add column if not exists business_yearly_usd numeric(12,2) not null default 290,
  add column if not exists business_included_users integer not null default 3,
  add column if not exists unlimited_monthly_usd numeric(12,2) not null default 299,
  add column if not exists unlimited_yearly_usd numeric(12,2) not null default 2990,
  add column if not exists unlimited_included_users integer not null default 5,
  add column if not exists credit_typical_min integer not null default 10,
  add column if not exists credit_typical_max integer not null default 250,
  add column if not exists high_value_threshold_usd numeric(16,2) not null default 1000000,
  add column if not exists high_value_credit_cap integer not null default 250;

alter table public.billing_settings drop constraint if exists billing_public_prices_valid;
alter table public.billing_settings add constraint billing_public_prices_valid check(
  credit_usd>0
  and business_monthly_usd>=0
  and business_yearly_usd>=0
  and business_included_users between 1 and 10000
  and unlimited_monthly_usd>=0
  and unlimited_yearly_usd>=0
  and unlimited_included_users between 1 and 10000
  and credit_typical_min>=0
  and credit_typical_max>=credit_typical_min
  and high_value_threshold_usd>0
  and high_value_credit_cap>=0
);

create or replace function public.public_pricing_snapshot()
returns table(
  mode text,
  credit_usd numeric,
  business_monthly_usd numeric,
  business_yearly_usd numeric,
  business_included_users integer,
  unlimited_monthly_usd numeric,
  unlimited_yearly_usd numeric,
  unlimited_included_users integer,
  credit_typical_min integer,
  credit_typical_max integer,
  high_value_threshold_usd numeric,
  high_value_credit_cap integer
)
language sql stable security definer
set search_path=public
as $$
  select
    b.mode,b.credit_usd,
    b.business_monthly_usd,b.business_yearly_usd,b.business_included_users,
    b.unlimited_monthly_usd,b.unlimited_yearly_usd,b.unlimited_included_users,
    b.credit_typical_min,b.credit_typical_max,b.high_value_threshold_usd,b.high_value_credit_cap
  from public.billing_settings b where b.id=1
$$;

create or replace function public.admin_update_pricing_parameters(
  p_credit_usd numeric,
  p_business_monthly numeric,
  p_business_yearly numeric,
  p_business_users integer,
  p_unlimited_monthly numeric,
  p_unlimited_yearly numeric,
  p_unlimited_users integer,
  p_credit_min integer,
  p_credit_max integer,
  p_high_value_threshold numeric,
  p_high_value_cap integer
) returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_credit_usd<=0
     or p_business_monthly<0 or p_business_yearly<0 or p_business_users not between 1 and 10000
     or p_unlimited_monthly<0 or p_unlimited_yearly<0 or p_unlimited_users not between 1 and 10000
     or p_credit_min<0 or p_credit_max<p_credit_min
     or p_high_value_threshold<=0 or p_high_value_cap<0
  then raise exception 'invalid pricing parameters'; end if;

  update public.billing_settings set
    credit_usd=p_credit_usd,
    business_monthly_usd=p_business_monthly,
    business_yearly_usd=p_business_yearly,
    business_included_users=p_business_users,
    unlimited_monthly_usd=p_unlimited_monthly,
    unlimited_yearly_usd=p_unlimited_yearly,
    unlimited_included_users=p_unlimited_users,
    credit_typical_min=p_credit_min,
    credit_typical_max=p_credit_max,
    high_value_threshold_usd=p_high_value_threshold,
    high_value_credit_cap=p_high_value_cap,
    updated_at=clock_timestamp(),
    updated_by=auth.uid()
  where id=1;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'pricing_parameters_updated','billing_settings',null,jsonb_build_object(
    'credit_usd',p_credit_usd,
    'business_monthly',p_business_monthly,'business_yearly',p_business_yearly,'business_users',p_business_users,
    'unlimited_monthly',p_unlimited_monthly,'unlimited_yearly',p_unlimited_yearly,'unlimited_users',p_unlimited_users,
    'credit_min',p_credit_min,'credit_max',p_credit_max,
    'high_value_threshold',p_high_value_threshold,'high_value_cap',p_high_value_cap
  ));
end $$;

create or replace function public.admin_update_credit_action(
  p_action text,
  p_credits integer,
  p_included_unlimited boolean,
  p_active boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_credits<0 or p_credits>10000 then raise exception 'invalid credit amount'; end if;

  update public.billing_action_catalog
  set base_credits=p_credits,
      included_in_unlimited=p_included_unlimited,
      is_active=p_active,
      updated_at=clock_timestamp()
  where action_code=p_action;

  if not found then raise exception 'credit action not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'credit_action_updated','billing_action',null,jsonb_build_object(
    'action_code',p_action,'credits',p_credits,'included_unlimited',p_included_unlimited,'active',p_active
  ));
end $$;

revoke execute on function public.public_pricing_snapshot() from public;
grant execute on function public.public_pricing_snapshot() to anon,authenticated;

revoke execute on function
  public.admin_update_pricing_parameters(numeric,numeric,numeric,integer,numeric,numeric,integer,integer,integer,numeric,integer),
  public.admin_update_credit_action(text,integer,boolean,boolean)
from public,anon,authenticated;

grant execute on function
  public.admin_update_pricing_parameters(numeric,numeric,numeric,integer,numeric,numeric,integer,integer,integer,numeric,integer),
  public.admin_update_credit_action(text,integer,boolean,boolean)
to authenticated;

commit;
