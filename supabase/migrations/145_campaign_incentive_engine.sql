-- WEONDU Platform Sahibi — Kampanyalar, teşvikler ve manuel Credit ödüllendirme motoru
begin;

create table if not exists public.platform_campaigns(
  id uuid primary key default gen_random_uuid(),
  name text not null check(char_length(trim(name)) between 3 and 160),
  description text,
  status text not null default 'draft' check(status in ('draft','scheduled','active','paused','ended')),
  audience_kind text not null check(audience_kind in ('person','company')),
  target_scope text not null default 'all' check(target_scope in ('all','individual','company','sector','city','coupon','referral')),
  benefit_kind text not null check(benefit_kind in (
    'subscription_discount_percent','subscription_fixed_price','free_period_days',
    'credit_grant','credit_bonus_percent','action_credit_discount_percent'
  )),
  discount_percent numeric check(discount_percent is null or (discount_percent>0 and discount_percent<=100)),
  fixed_price numeric check(fixed_price is null or fixed_price>=0),
  currency text not null default 'USD' check(currency ~ '^[A-Z]{3}$'),
  credit_amount integer check(credit_amount is null or credit_amount>0),
  credit_bonus_percent numeric check(credit_bonus_percent is null or (credit_bonus_percent>0 and credit_bonus_percent<=1000)),
  free_days integer check(free_days is null or (free_days>0 and free_days<=3660)),
  action_code text references public.billing_action_catalog(action_code) on delete set null,
  target_user_id uuid references public.profiles(id) on delete cascade,
  target_company_id uuid references public.companies(id) on delete cascade,
  target_sector text,
  target_city text,
  coupon_code text,
  referral_code text,
  starts_at timestamptz,
  ends_at timestamptz,
  per_target_limit integer not null default 1 check(per_target_limit between 1 and 100),
  total_redemption_limit integer check(total_redemption_limit is null or total_redemption_limit>0),
  credit_budget_limit integer check(credit_budget_limit is null or credit_budget_limit>0),
  auto_apply boolean not null default false,
  notes text,
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint platform_campaign_period_valid check(ends_at is null or starts_at is null or ends_at>starts_at)
);

create unique index if not exists platform_campaign_coupon_uq
  on public.platform_campaigns(lower(coupon_code))
  where coupon_code is not null and btrim(coupon_code)<>'';

create unique index if not exists platform_campaign_referral_uq
  on public.platform_campaigns(lower(referral_code))
  where referral_code is not null and btrim(referral_code)<>'';

create index if not exists platform_campaign_status_period_idx
  on public.platform_campaigns(status,starts_at,ends_at);

create index if not exists platform_campaign_audience_idx
  on public.platform_campaigns(audience_kind,target_scope);

create table if not exists public.platform_campaign_redemptions(
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.platform_campaigns(id) on delete cascade,
  target_kind text not null check(target_kind in ('person','company')),
  target_user_id uuid references public.profiles(id) on delete cascade,
  target_company_id uuid references public.companies(id) on delete cascade,
  applied_by uuid not null references public.profiles(id),
  credits_granted integer not null default 0 check(credits_granted>=0),
  benefit_snapshot jsonb not null default '{}'::jsonb,
  note text,
  created_at timestamptz not null default now(),
  constraint platform_campaign_redemption_target check(
    (target_kind='person' and target_user_id is not null and target_company_id is null)
    or
    (target_kind='company' and target_company_id is not null and target_user_id is null)
  )
);

create index if not exists platform_campaign_redemptions_campaign_idx
  on public.platform_campaign_redemptions(campaign_id,created_at desc);
create index if not exists platform_campaign_redemptions_user_idx
  on public.platform_campaign_redemptions(target_user_id,created_at desc)
  where target_user_id is not null;
create index if not exists platform_campaign_redemptions_company_idx
  on public.platform_campaign_redemptions(target_company_id,created_at desc)
  where target_company_id is not null;

create table if not exists public.platform_credit_grants(
  id uuid primary key default gen_random_uuid(),
  target_kind text not null check(target_kind in ('person','company')),
  target_user_id uuid references public.profiles(id) on delete cascade,
  target_company_id uuid references public.companies(id) on delete cascade,
  credits integer not null check(credits>0 and credits<=10000000),
  purpose text not null check(purpose in ('incentive','reward','compensation','campaign','other')),
  reason text not null check(char_length(trim(reason)) between 3 and 1000),
  campaign_id uuid references public.platform_campaigns(id) on delete set null,
  granted_by uuid not null references public.profiles(id),
  balance_after integer not null check(balance_after>=0),
  created_at timestamptz not null default now(),
  constraint platform_credit_grant_target check(
    (target_kind='person' and target_user_id is not null and target_company_id is null)
    or
    (target_kind='company' and target_company_id is not null and target_user_id is null)
  )
);

create index if not exists platform_credit_grants_created_idx
  on public.platform_credit_grants(created_at desc);
create index if not exists platform_credit_grants_user_idx
  on public.platform_credit_grants(target_user_id,created_at desc)
  where target_user_id is not null;
create index if not exists platform_credit_grants_company_idx
  on public.platform_credit_grants(target_company_id,created_at desc)
  where target_company_id is not null;

alter table public.platform_campaigns enable row level security;
alter table public.platform_campaign_redemptions enable row level security;
alter table public.platform_credit_grants enable row level security;

revoke all on public.platform_campaigns,public.platform_campaign_redemptions,public.platform_credit_grants
from anon,authenticated;
grant select on public.platform_campaigns,public.platform_campaign_redemptions,public.platform_credit_grants
to authenticated;

drop policy if exists platform_campaigns_owner_read on public.platform_campaigns;
create policy platform_campaigns_owner_read on public.platform_campaigns
for select to authenticated using(public.platform_owner());

drop policy if exists platform_campaign_redemptions_owner_read on public.platform_campaign_redemptions;
create policy platform_campaign_redemptions_owner_read on public.platform_campaign_redemptions
for select to authenticated using(public.platform_owner());

drop policy if exists platform_credit_grants_owner_read on public.platform_credit_grants;
create policy platform_credit_grants_owner_read on public.platform_credit_grants
for select to authenticated using(public.platform_owner());

create or replace function public.admin_upsert_platform_campaign(
  p_campaign uuid,
  p_name text,
  p_description text,
  p_status text,
  p_audience_kind text,
  p_target_scope text,
  p_benefit_kind text,
  p_discount_percent numeric,
  p_fixed_price numeric,
  p_currency text,
  p_credit_amount integer,
  p_credit_bonus_percent numeric,
  p_free_days integer,
  p_action_code text,
  p_target_user uuid,
  p_target_company uuid,
  p_target_sector text,
  p_target_city text,
  p_coupon_code text,
  p_referral_code text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_per_target_limit integer,
  p_total_redemption_limit integer,
  p_credit_budget_limit integer,
  p_auto_apply boolean,
  p_notes text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  v_id uuid;
  v_currency text:=upper(trim(coalesce(p_currency,'USD')));
begin
  if not public.platform_owner() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 3 and 160 then raise exception 'invalid campaign name'; end if;
  if p_status not in ('draft','scheduled','active','paused','ended') then raise exception 'invalid campaign status'; end if;
  if p_audience_kind not in ('person','company') then raise exception 'invalid audience kind'; end if;
  if p_target_scope not in ('all','individual','company','sector','city','coupon','referral') then raise exception 'invalid target scope'; end if;
  if p_benefit_kind not in ('subscription_discount_percent','subscription_fixed_price','free_period_days','credit_grant','credit_bonus_percent','action_credit_discount_percent')
  then raise exception 'invalid benefit kind'; end if;
  if v_currency !~ '^[A-Z]{3}$' then raise exception 'invalid currency'; end if;
  if p_per_target_limit is null or p_per_target_limit not between 1 and 100 then raise exception 'invalid per target limit'; end if;
  if p_total_redemption_limit is not null and p_total_redemption_limit<=0 then raise exception 'invalid redemption limit'; end if;
  if p_credit_budget_limit is not null and p_credit_budget_limit<=0 then raise exception 'invalid credit budget'; end if;
  if p_ends_at is not null and p_starts_at is not null and p_ends_at<=p_starts_at then raise exception 'invalid campaign period'; end if;

  if p_benefit_kind in ('subscription_discount_percent','action_credit_discount_percent')
     and (p_discount_percent is null or p_discount_percent<=0 or p_discount_percent>100)
  then raise exception 'discount percent required'; end if;
  if p_benefit_kind='subscription_fixed_price' and (p_fixed_price is null or p_fixed_price<0)
  then raise exception 'fixed price required'; end if;
  if p_benefit_kind='credit_grant' and (p_credit_amount is null or p_credit_amount<=0)
  then raise exception 'credit amount required'; end if;
  if p_benefit_kind='credit_bonus_percent' and (p_credit_bonus_percent is null or p_credit_bonus_percent<=0 or p_credit_bonus_percent>1000)
  then raise exception 'credit bonus percent required'; end if;
  if p_benefit_kind='free_period_days' and (p_free_days is null or p_free_days<=0 or p_free_days>3660)
  then raise exception 'free days required'; end if;
  if p_benefit_kind='action_credit_discount_percent' and (p_action_code is null or not exists(select 1 from public.billing_action_catalog where action_code=p_action_code))
  then raise exception 'billing action required'; end if;

  if p_target_scope='individual' and (p_audience_kind<>'person' or p_target_user is null) then raise exception 'target user required'; end if;
  if p_target_scope='company' and (p_audience_kind<>'company' or p_target_company is null) then raise exception 'target company required'; end if;
  if p_target_scope='sector' and (p_audience_kind<>'company' or nullif(trim(coalesce(p_target_sector,'')),'') is null) then raise exception 'target sector required'; end if;
  if p_target_scope='city' and (p_audience_kind<>'company' or nullif(trim(coalesce(p_target_city,'')),'') is null) then raise exception 'target city required'; end if;
  if p_target_scope='coupon' and nullif(trim(coalesce(p_coupon_code,'')),'') is null then raise exception 'coupon code required'; end if;
  if p_target_scope='referral' and nullif(trim(coalesce(p_referral_code,'')),'') is null then raise exception 'referral code required'; end if;

  if p_campaign is null then
    insert into public.platform_campaigns(
      name,description,status,audience_kind,target_scope,benefit_kind,
      discount_percent,fixed_price,currency,credit_amount,credit_bonus_percent,free_days,action_code,
      target_user_id,target_company_id,target_sector,target_city,coupon_code,referral_code,
      starts_at,ends_at,per_target_limit,total_redemption_limit,credit_budget_limit,auto_apply,notes,
      created_by,updated_by
    ) values(
      trim(p_name),nullif(trim(coalesce(p_description,'')),''),
      p_status,p_audience_kind,p_target_scope,p_benefit_kind,
      p_discount_percent,p_fixed_price,v_currency,p_credit_amount,p_credit_bonus_percent,p_free_days,p_action_code,
      p_target_user,p_target_company,nullif(trim(coalesce(p_target_sector,'')),''),
      nullif(trim(coalesce(p_target_city,'')),''),
      nullif(upper(trim(coalesce(p_coupon_code,''))),''),
      nullif(lower(trim(coalesce(p_referral_code,''))),''),
      p_starts_at,p_ends_at,p_per_target_limit,p_total_redemption_limit,p_credit_budget_limit,coalesce(p_auto_apply,false),
      nullif(trim(coalesce(p_notes,'')),''),
      auth.uid(),auth.uid()
    ) returning id into v_id;
  else
    update public.platform_campaigns set
      name=trim(p_name),
      description=nullif(trim(coalesce(p_description,'')),''),
      status=p_status,
      audience_kind=p_audience_kind,
      target_scope=p_target_scope,
      benefit_kind=p_benefit_kind,
      discount_percent=p_discount_percent,
      fixed_price=p_fixed_price,
      currency=v_currency,
      credit_amount=p_credit_amount,
      credit_bonus_percent=p_credit_bonus_percent,
      free_days=p_free_days,
      action_code=p_action_code,
      target_user_id=p_target_user,
      target_company_id=p_target_company,
      target_sector=nullif(trim(coalesce(p_target_sector,'')),''),
      target_city=nullif(trim(coalesce(p_target_city,'')),''),
      coupon_code=nullif(upper(trim(coalesce(p_coupon_code,''))),''),
      referral_code=nullif(lower(trim(coalesce(p_referral_code,''))),''),
      starts_at=p_starts_at,
      ends_at=p_ends_at,
      per_target_limit=p_per_target_limit,
      total_redemption_limit=p_total_redemption_limit,
      credit_budget_limit=p_credit_budget_limit,
      auto_apply=coalesce(p_auto_apply,false),
      notes=nullif(trim(coalesce(p_notes,'')),''),
      updated_by=auth.uid(),
      updated_at=clock_timestamp()
    where id=p_campaign
    returning id into v_id;
    if v_id is null then raise exception 'campaign not found'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_campaign_saved','platform_campaign',v_id,
    jsonb_build_object('status',p_status,'audience_kind',p_audience_kind,'target_scope',p_target_scope,'benefit_kind',p_benefit_kind));

  return v_id;
end
$$;

create or replace function public.admin_set_platform_campaign_status(p_campaign uuid,p_status text)
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  if not public.platform_owner() then raise exception 'not authorized'; end if;
  if p_status not in ('draft','scheduled','active','paused','ended') then raise exception 'invalid campaign status'; end if;

  update public.platform_campaigns
  set status=p_status,updated_by=auth.uid(),updated_at=clock_timestamp()
  where id=p_campaign;
  if not found then raise exception 'campaign not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_campaign_status_changed','platform_campaign',p_campaign,jsonb_build_object('status',p_status));
end
$$;

create or replace function public.admin_grant_customer_credits(
  p_target_kind text,
  p_target uuid,
  p_credits integer,
  p_purpose text,
  p_reason text,
  p_campaign uuid default null
) returns integer
language plpgsql
security definer
set search_path=public
as $$
declare
  v_balance integer;
  v_grant uuid;
begin
  if not public.platform_owner() then raise exception 'not authorized'; end if;
  if p_target_kind not in ('person','company') then raise exception 'invalid target kind'; end if;
  if p_credits is null or p_credits<=0 or p_credits>10000000 then raise exception 'invalid credit amount'; end if;
  if p_purpose not in ('incentive','reward','compensation','campaign','other') then raise exception 'invalid purpose'; end if;
  if char_length(trim(coalesce(p_reason,''))) not between 3 and 1000 then raise exception 'reason required'; end if;
  if p_campaign is not null and not exists(select 1 from public.platform_campaigns where id=p_campaign) then raise exception 'campaign not found'; end if;

  if p_target_kind='person' then
    if not exists(select 1 from public.profiles where id=p_target and is_active) then raise exception 'active user not found'; end if;
    insert into public.personal_credit_wallets(user_id,balance_credits)
    values(p_target,p_credits)
    on conflict(user_id) do update
      set balance_credits=public.personal_credit_wallets.balance_credits+p_credits,
          updated_at=clock_timestamp()
    returning balance_credits into v_balance;

    insert into public.personal_credit_ledger(
      user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
    ) values(
      p_target,p_credits,v_balance,'grant','platform_grant',coalesce(p_campaign::text,'manual'),
      '['||p_purpose||'] '||trim(p_reason)
    );
  else
    if not exists(select 1 from public.companies where id=p_target and is_active) then raise exception 'active company not found'; end if;
    insert into public.company_credit_wallets(company_id,balance_credits)
    values(p_target,p_credits)
    on conflict(company_id) do update
      set balance_credits=public.company_credit_wallets.balance_credits+p_credits,
          updated_at=clock_timestamp()
    returning balance_credits into v_balance;

    insert into public.company_credit_ledger(
      company_id,actor_user_id,delta_credits,balance_after,reason_code,note
    ) values(
      p_target,auth.uid(),p_credits,v_balance,'grant','['||p_purpose||'] '||trim(p_reason)
    );
  end if;

  insert into public.platform_credit_grants(
    target_kind,target_user_id,target_company_id,credits,purpose,reason,campaign_id,granted_by,balance_after
  ) values(
    p_target_kind,
    case when p_target_kind='person' then p_target else null end,
    case when p_target_kind='company' then p_target else null end,
    p_credits,p_purpose,trim(p_reason),p_campaign,auth.uid(),v_balance
  ) returning id into v_grant;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_credit_granted',p_target_kind,p_target,
    jsonb_build_object('grant_id',v_grant,'credits',p_credits,'purpose',p_purpose,'reason',trim(p_reason),'balance_after',v_balance,'campaign_id',p_campaign));

  return v_balance;
end
$$;

create or replace function public.admin_apply_campaign_to_target(
  p_campaign uuid,
  p_target_kind text,
  p_target uuid,
  p_note text default null
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  c public.platform_campaigns;
  v_count integer;
  v_total integer;
  v_used_credits bigint;
  v_redemption uuid;
  v_balance integer;
  v_credits integer:=0;
begin
  if not public.platform_owner() then raise exception 'not authorized'; end if;

  select * into c from public.platform_campaigns where id=p_campaign for update;
  if c.id is null then raise exception 'campaign not found'; end if;
  if c.status<>'active' then raise exception 'campaign is not active'; end if;
  if c.starts_at is not null and c.starts_at>clock_timestamp() then raise exception 'campaign has not started'; end if;
  if c.ends_at is not null and c.ends_at<=clock_timestamp() then raise exception 'campaign has ended'; end if;
  if p_target_kind<>c.audience_kind then raise exception 'target kind does not match campaign'; end if;

  if p_target_kind='person' then
    if not exists(select 1 from public.profiles where id=p_target and is_active) then raise exception 'active user not found'; end if;
    if c.target_scope='individual' and c.target_user_id<>p_target then raise exception 'user not eligible'; end if;
    if c.target_scope in ('company','sector','city') then raise exception 'user not eligible'; end if;
    select count(*) into v_count from public.platform_campaign_redemptions where campaign_id=c.id and target_user_id=p_target;
  else
    if not exists(select 1 from public.companies where id=p_target and is_active) then raise exception 'active company not found'; end if;
    if c.target_scope='company' and c.target_company_id<>p_target then raise exception 'company not eligible'; end if;
    if c.target_scope='sector' and not exists(select 1 from public.companies where id=p_target and lower(coalesce(sector,''))=lower(c.target_sector)) then raise exception 'company sector not eligible'; end if;
    if c.target_scope='city' and not exists(select 1 from public.companies where id=p_target and lower(coalesce(city,''))=lower(c.target_city)) then raise exception 'company city not eligible'; end if;
    if c.target_scope='individual' then raise exception 'company not eligible'; end if;
    select count(*) into v_count from public.platform_campaign_redemptions where campaign_id=c.id and target_company_id=p_target;
  end if;

  if v_count>=c.per_target_limit then raise exception 'campaign target limit reached'; end if;

  select count(*) into v_total from public.platform_campaign_redemptions where campaign_id=c.id;
  if c.total_redemption_limit is not null and v_total>=c.total_redemption_limit then raise exception 'campaign total limit reached'; end if;

  if c.benefit_kind='credit_grant' then
    v_credits:=coalesce(c.credit_amount,0);
    select coalesce(sum(credits_granted),0) into v_used_credits from public.platform_campaign_redemptions where campaign_id=c.id;
    if c.credit_budget_limit is not null and v_used_credits+v_credits>c.credit_budget_limit then raise exception 'campaign credit budget exceeded'; end if;

    if p_target_kind='person' then
      insert into public.personal_credit_wallets(user_id,balance_credits)
      values(p_target,v_credits)
      on conflict(user_id) do update
        set balance_credits=public.personal_credit_wallets.balance_credits+v_credits,
            updated_at=clock_timestamp()
      returning balance_credits into v_balance;

      insert into public.personal_credit_ledger(
        user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
      ) values(
        p_target,v_credits,v_balance,'grant','platform_campaign',c.id::text,
        'Kampanya: '||c.name||coalesce(' · '||nullif(trim(coalesce(p_note,'')),''),'')
      );
    else
      insert into public.company_credit_wallets(company_id,balance_credits)
      values(p_target,v_credits)
      on conflict(company_id) do update
        set balance_credits=public.company_credit_wallets.balance_credits+v_credits,
            updated_at=clock_timestamp()
      returning balance_credits into v_balance;

      insert into public.company_credit_ledger(
        company_id,actor_user_id,delta_credits,balance_after,reason_code,note
      ) values(
        p_target,auth.uid(),v_credits,v_balance,'grant',
        'Kampanya: '||c.name||coalesce(' · '||nullif(trim(coalesce(p_note,'')),''),'')
      );
    end if;

    insert into public.platform_credit_grants(
      target_kind,target_user_id,target_company_id,credits,purpose,reason,campaign_id,granted_by,balance_after
    ) values(
      p_target_kind,
      case when p_target_kind='person' then p_target else null end,
      case when p_target_kind='company' then p_target else null end,
      v_credits,'campaign','Kampanya: '||c.name,c.id,auth.uid(),v_balance
    );
  end if;

  insert into public.platform_campaign_redemptions(
    campaign_id,target_kind,target_user_id,target_company_id,applied_by,credits_granted,benefit_snapshot,note
  ) values(
    c.id,p_target_kind,
    case when p_target_kind='person' then p_target else null end,
    case when p_target_kind='company' then p_target else null end,
    auth.uid(),v_credits,
    jsonb_build_object(
      'benefit_kind',c.benefit_kind,
      'discount_percent',c.discount_percent,
      'fixed_price',c.fixed_price,
      'currency',c.currency,
      'credit_amount',c.credit_amount,
      'credit_bonus_percent',c.credit_bonus_percent,
      'free_days',c.free_days,
      'action_code',c.action_code,
      'coupon_code',c.coupon_code,
      'referral_code',c.referral_code
    ),
    nullif(trim(coalesce(p_note,'')),'')
  ) returning id into v_redemption;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_campaign_applied',p_target_kind,p_target,
    jsonb_build_object('campaign_id',c.id,'redemption_id',v_redemption,'benefit_kind',c.benefit_kind,'credits_granted',v_credits));

  return v_redemption;
end
$$;

create or replace function public.admin_campaign_preview(p_campaign uuid)
returns table(
  eligible_count integer,
  redeemed_count integer,
  remaining_redemptions integer,
  credits_granted bigint,
  max_credit_exposure bigint
)
language plpgsql
stable
security definer
set search_path=public
as $$
declare
  c public.platform_campaigns;
  v_eligible integer:=0;
  v_redeemed integer:=0;
  v_remaining integer;
  v_granted bigint:=0;
  v_exposure bigint:=0;
begin
  if not public.platform_owner() then raise exception 'not authorized'; end if;
  select * into c from public.platform_campaigns where id=p_campaign;
  if c.id is null then raise exception 'campaign not found'; end if;

  if c.audience_kind='person' then
    if c.target_scope='individual' then
      select count(*)::integer into v_eligible from public.profiles where id=c.target_user_id and is_active;
    else
      select count(*)::integer into v_eligible from public.profiles where is_active;
    end if;
  else
    if c.target_scope='company' then
      select count(*)::integer into v_eligible from public.companies where id=c.target_company_id and is_active;
    elsif c.target_scope='sector' then
      select count(*)::integer into v_eligible from public.companies where is_active and lower(coalesce(sector,''))=lower(c.target_sector);
    elsif c.target_scope='city' then
      select count(*)::integer into v_eligible from public.companies where is_active and lower(coalesce(city,''))=lower(c.target_city);
    else
      select count(*)::integer into v_eligible from public.companies where is_active;
    end if;
  end if;

  select count(*)::integer,coalesce(sum(r.credits_granted),0)::bigint
  into v_redeemed,v_granted
  from public.platform_campaign_redemptions r
  where r.campaign_id=c.id;

  if c.total_redemption_limit is null then
    v_remaining:=greatest(v_eligible*c.per_target_limit-v_redeemed,0);
  else
    v_remaining:=greatest(least(c.total_redemption_limit,v_eligible*c.per_target_limit)-v_redeemed,0);
  end if;

  if c.benefit_kind='credit_grant' then
    v_exposure:=v_remaining::bigint*coalesce(c.credit_amount,0)::bigint;
    if c.credit_budget_limit is not null then
      v_exposure:=least(v_exposure,greatest(c.credit_budget_limit::bigint-v_granted,0));
    end if;
  end if;

  return query select v_eligible,v_redeemed,v_remaining,v_granted,v_exposure;
end
$$;

create or replace function public.current_campaign_entitlements()
returns table(
  redemption_id uuid,
  campaign_id uuid,
  campaign_name text,
  benefit_kind text,
  benefit_snapshot jsonb,
  created_at timestamptz
)
language sql
stable
security definer
set search_path=public
as $$
  select r.id,c.id,c.name,c.benefit_kind,r.benefit_snapshot,r.created_at
  from public.platform_campaign_redemptions r
  join public.platform_campaigns c on c.id=r.campaign_id
  where
    (r.target_kind='person' and r.target_user_id=auth.uid())
    or
    (
      r.target_kind='company'
      and exists(
        select 1 from public.company_members cm
        where cm.user_id=auth.uid() and cm.company_id=r.target_company_id
      )
    )
  order by r.created_at desc
$$;

revoke execute on function public.admin_upsert_platform_campaign(uuid,text,text,text,text,text,text,numeric,numeric,text,integer,numeric,integer,text,uuid,uuid,text,text,text,text,timestamptz,timestamptz,integer,integer,integer,boolean,text)
from public,anon,authenticated;
grant execute on function public.admin_upsert_platform_campaign(uuid,text,text,text,text,text,text,numeric,numeric,text,integer,numeric,integer,text,uuid,uuid,text,text,text,text,timestamptz,timestamptz,integer,integer,integer,boolean,text)
to authenticated;

revoke execute on function public.admin_set_platform_campaign_status(uuid,text),
  public.admin_grant_customer_credits(text,uuid,integer,text,text,uuid),
  public.admin_apply_campaign_to_target(uuid,text,uuid,text),
  public.admin_campaign_preview(uuid)
from public,anon,authenticated;
grant execute on function public.admin_set_platform_campaign_status(uuid,text),
  public.admin_grant_customer_credits(text,uuid,integer,text,text,uuid),
  public.admin_apply_campaign_to_target(uuid,text,uuid,text),
  public.admin_campaign_preview(uuid)
to authenticated;

revoke execute on function public.current_campaign_entitlements() from public,anon,authenticated;
grant execute on function public.current_campaign_entitlements() to authenticated;

commit;
