begin;

alter table public.platform_revenue_events
  add column if not exists revenue_subtype text,
  add column if not exists advertising_campaign_id uuid references public.ad_campaigns(id) on delete set null;

alter table public.platform_revenue_events
  drop constraint if exists platform_revenue_events_revenue_subtype_check;
alter table public.platform_revenue_events
  add constraint platform_revenue_events_revenue_subtype_check
  check(revenue_subtype is null or revenue_subtype in ('boost','targeted','sponsorship'));

create index if not exists platform_revenue_events_ad_campaign_idx
  on public.platform_revenue_events(advertising_campaign_id,occurred_at desc);
create index if not exists platform_revenue_events_ad_subtype_idx
  on public.platform_revenue_events(revenue_type,revenue_subtype,occurred_at desc);

create or replace function public.ad_nominal_effective_spend(p_campaign uuid)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  p public.advertising_products;
  effective_now timestamptz;
  elapsed_seconds numeric;
  total_seconds numeric;
begin
  select * into c from public.ad_campaigns where id=p_campaign;
  if c.id is null then return 0; end if;
  select * into p from public.advertising_products where code=c.product_code;
  if p.code is null then return 0; end if;

  if p.billing_model='qualified_click' then
    return greatest(0,least(c.budget_credits,c.nominal_spent_credits));
  end if;

  if c.status in ('draft','pending_review','rejected') then return 0; end if;

  effective_now:=case
    when c.status='cancelled' then least(coalesce(c.updated_at,clock_timestamp()),c.ends_at)
    when c.status='completed' then c.ends_at
    when c.status='paused' and c.paused_at is not null then c.paused_at
    else least(clock_timestamp(),c.ends_at)
  end;

  total_seconds:=greatest(1,extract(epoch from (c.ends_at-c.starts_at))-c.paused_seconds);
  elapsed_seconds:=greatest(0,
    extract(epoch from (effective_now-c.starts_at))
    -c.paused_seconds
  );

  return least(
    c.budget_credits,
    greatest(0,ceil(c.budget_credits*least(1,elapsed_seconds/total_seconds))::integer)
  );
end $$;

create or replace function public.admin_record_advertising_payment(
  p_campaign uuid,
  p_amount numeric,
  p_currency text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  s public.advertising_settings;
  revenue_id uuid;
  note_value text;
begin
  if not (
    public.platform_owner()
    or public.platform_has_any_permission(array['advertising.manage','reports.manage'])
  ) then
    raise exception 'not authorized';
  end if;

  if p_campaign is null
     or p_amount<=0 or p_amount>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$'
     or char_length(coalesce(p_note,''))>1000
  then
    raise exception 'invalid advertising payment';
  end if;

  select * into c from public.ad_campaigns where id=p_campaign;
  if c.id is null then raise exception 'campaign not found'; end if;
  if c.status in ('rejected','cancelled') then raise exception 'campaign is closed'; end if;

  select * into s from public.advertising_settings where id=1;
  if coalesce(s.mode,'preview')<>'commercial' then
    raise exception 'advertising commercial mode required';
  end if;

  note_value:=coalesce(
    nullif(trim(coalesce(p_note,'')),''),
    case c.product_code
      when 'boost' then 'Öne Çıkar doğrudan tahsilatı'
      when 'targeted' then 'Hedefli Tanıtım doğrudan tahsilatı'
      when 'sponsorship' then 'Sponsorluk doğrudan tahsilatı'
      else 'Reklam doğrudan tahsilatı'
    end||' · '||c.name
  );

  insert into public.platform_revenue_events(
    company_id,user_id,revenue_type,revenue_subtype,advertising_campaign_id,
    amount,currency,description,recorded_by,occurred_at
  ) values(
    c.owner_company_id,c.owner_user_id,'advertising',c.product_code,c.id,
    p_amount,upper(trim(p_currency)),note_value,auth.uid(),clock_timestamp()
  )
  returning id into revenue_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'advertising_payment_recorded','platform_revenue',revenue_id,
    jsonb_build_object(
      'campaign_id',c.id,'product_code',c.product_code,
      'amount',p_amount,'currency',upper(trim(p_currency))
    )
  );

  return revenue_id;
end $$;

create or replace function public.admin_advertising_financial_snapshot(p_period text)
returns jsonb
language plpgsql stable security definer
set search_path=public
as $$
declare
  since_at timestamptz;
  mode_value text;
  credit_usd_value numeric;
  result_value jsonb;
begin
  if not (
    public.platform_owner()
    or public.platform_has_permission('advertising.view')
    or public.platform_has_permission('reports.financial')
  ) then
    raise exception 'not authorized';
  end if;

  since_at:=case
    when p_period='day' then date_trunc('day',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'
    when p_period='month' then date_trunc('month',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'
    when p_period='year' then date_trunc('year',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'
    else null end;
  if since_at is null then raise exception 'invalid report period'; end if;

  select mode into mode_value from public.advertising_settings where id=1;
  select credit_usd into credit_usd_value from public.billing_settings where id=1;

  with product_metrics as (
    select
      p.code,
      p.name,
      count(c.id) filter(where c.created_at>=since_at)::bigint as campaigns_created,
      count(c.id) filter(
        where c.status='active' and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()
      )::bigint as active_campaigns,
      coalesce(sum(case when c.created_at>=since_at then c.budget_credits else 0 end),0)::bigint as budget_credits,
      coalesce(sum(case when c.created_at>=since_at then c.charged_credits else 0 end),0)::bigint as charged_credits,
      coalesce(sum(case when c.created_at>=since_at then public.ad_effective_spend(c.id) else 0 end),0)::bigint as effective_credits,
      coalesce(sum(case when c.created_at>=since_at then public.ad_nominal_effective_spend(c.id) else 0 end),0)::bigint as nominal_effective_credits
    from public.advertising_products p
    left join public.ad_campaigns c on c.product_code=p.code
    where p.code in ('boost','targeted','sponsorship')
    group by p.code,p.name
  ),
  direct_revenue as (
    select
      revenue_subtype as code,
      currency,
      round(sum(amount),2) as amount
    from public.platform_revenue_events
    where revenue_type='advertising'
      and occurred_at>=since_at
      and revenue_subtype in ('boost','targeted','sponsorship')
    group by revenue_subtype,currency
  ),
  direct_total as (
    select currency,round(sum(amount),2) as amount
    from public.platform_revenue_events
    where revenue_type='advertising' and occurred_at>=since_at
    group by currency
  ),
  credit_cash as (
    select currency,round(sum(amount),2) as amount
    from public.platform_revenue_events
    where revenue_type='credit_purchase' and occurred_at>=since_at
    group by currency
  )
  select jsonb_build_object(
    'period',p_period,
    'period_start',since_at,
    'mode',coalesce(mode_value,'preview'),
    'credit_usd',coalesce(credit_usd_value,1),
    'products',coalesce((
      select jsonb_object_agg(
        pm.code,
        jsonb_build_object(
          'name',pm.name,
          'campaigns_created',pm.campaigns_created,
          'active_campaigns',pm.active_campaigns,
          'budget_credits',pm.budget_credits,
          'charged_credits',pm.charged_credits,
          'effective_credits',pm.effective_credits,
          'nominal_effective_credits',pm.nominal_effective_credits,
          'nominal_value_usd',round(pm.nominal_effective_credits*coalesce(credit_usd_value,1),2),
          'direct_revenue',coalesce((
            select jsonb_agg(jsonb_build_object('currency',d.currency,'amount',d.amount) order by d.currency)
            from direct_revenue d where d.code=pm.code
          ),'[]'::jsonb)
        )
      ) from product_metrics pm
    ),'{}'::jsonb),
    'direct_revenue_by_currency',coalesce((
      select jsonb_agg(jsonb_build_object('currency',d.currency,'amount',d.amount) order by d.currency)
      from direct_total d
    ),'[]'::jsonb),
    'credit_purchase_revenue_by_currency',coalesce((
      select jsonb_agg(jsonb_build_object('currency',c.currency,'amount',c.amount) order by c.currency)
      from credit_cash c
    ),'[]'::jsonb),
    'accounting_note','Credit satın alma tahsilatı nakit gelir defterinde bir kez sayılır; kampanya Credit tüketimi ikinci kez nakit gelir olarak toplanmaz.'
  ) into result_value;

  return result_value;
end $$;

revoke execute on function public.ad_nominal_effective_spend(uuid),
  public.admin_record_advertising_payment(uuid,numeric,text,text),
  public.admin_advertising_financial_snapshot(text)
from public,anon,authenticated;

grant execute on function public.admin_record_advertising_payment(uuid,numeric,text,text),
  public.admin_advertising_financial_snapshot(text)
to authenticated;

commit;
