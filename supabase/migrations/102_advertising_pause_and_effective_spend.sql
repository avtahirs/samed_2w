begin;

alter table public.ad_campaigns
  add column if not exists paused_at timestamptz,
  add column if not exists paused_seconds bigint not null default 0 check(paused_seconds>=0);

create or replace function public.ad_effective_spend(p_campaign uuid)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  p public.advertising_products;
  elapsed_seconds numeric;
  total_seconds numeric;
begin
  select * into c from public.ad_campaigns where id=p_campaign;
  if c.id is null then return 0; end if;
  select * into p from public.advertising_products where code=c.product_code;
  if p.billing_model='qualified_click' then return c.spent_credits; end if;
  if c.charged_credits<=0 then return 0; end if;
  if c.status in ('cancelled','completed') then
    return greatest(0,c.charged_credits-c.refunded_credits);
  end if;
  if c.status in ('draft','pending_review','rejected') then return 0; end if;

  total_seconds:=greatest(1,extract(epoch from (c.ends_at-c.starts_at))-c.paused_seconds);
  elapsed_seconds:=greatest(0,
    extract(epoch from (least(clock_timestamp(),c.ends_at)-c.starts_at))
    -c.paused_seconds
    -case when c.paused_at is not null then extract(epoch from (clock_timestamp()-c.paused_at)) else 0 end
  );
  return least(c.charged_credits,greatest(0,ceil(c.charged_credits*least(1,elapsed_seconds/total_seconds))::integer));
end $$;

create or replace function public.my_ad_campaign_effective_spend(p_campaign uuid)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.ad_campaign_owner_allowed(p_campaign) then raise exception 'not authorized'; end if;
  return public.ad_effective_spend(p_campaign);
end $$;

create or replace function public.set_ad_campaign_state(p_campaign uuid,p_action text)
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  p public.advertising_products;
  s public.advertising_settings;
  refund_value integer:=0;
  new_balance integer;
  earned_value integer:=0;
  pause_duration interval;
begin
  if not public.ad_campaign_owner_allowed(p_campaign) then raise exception 'not authorized'; end if;
  select * into c from public.ad_campaigns where id=p_campaign for update;
  if c.id is null then raise exception 'campaign not found'; end if;
  select * into p from public.advertising_products where code=c.product_code;
  select * into s from public.advertising_settings where id=1;

  if p_action='pause' then
    if c.status<>'active' then raise exception 'campaign is not active'; end if;
    update public.ad_campaigns set status='paused',paused_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=c.id;
    return 0;
  elsif p_action='resume' then
    if c.status<>'paused' or c.paused_at is null then raise exception 'campaign cannot be resumed'; end if;
    pause_duration:=clock_timestamp()-c.paused_at;
    update public.ad_campaigns set
      status='active',
      paused_seconds=paused_seconds+greatest(0,extract(epoch from pause_duration)::bigint),
      ends_at=ends_at+pause_duration,
      paused_at=null,
      updated_at=clock_timestamp()
    where id=c.id;
    return 0;
  elsif p_action<>'cancel' then
    raise exception 'invalid campaign action';
  end if;

  if c.status in ('cancelled','completed','rejected') then raise exception 'campaign already closed'; end if;

  if s.mode='commercial' and c.charged_credits>0 and c.status in ('active','paused') then
    earned_value:=public.ad_effective_spend(c.id);
    if p.billing_model='qualified_click' then earned_value:=c.spent_credits; end if;
    refund_value:=greatest(0,c.charged_credits-earned_value-c.refunded_credits);

    if refund_value>0 then
      if c.owner_kind='company' then
        update public.company_credit_wallets
        set balance_credits=balance_credits+refund_value,updated_at=clock_timestamp()
        where company_id=c.owner_company_id returning balance_credits into new_balance;
        insert into public.company_credit_ledger(
          company_id,actor_user_id,delta_credits,balance_after,reason_code,note
        ) values(
          c.owner_company_id,auth.uid(),refund_value,new_balance,'advertising_refund',
          'Kullanılmayan reklam Credit iadesi · '||c.name||' · '||c.id::text
        );
      else
        update public.personal_credit_wallets
        set balance_credits=balance_credits+refund_value,updated_at=clock_timestamp()
        where user_id=c.owner_user_id returning balance_credits into new_balance;
        insert into public.personal_credit_ledger(
          user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
        ) values(
          c.owner_user_id,refund_value,new_balance,'advertising_refund','ad_campaign',c.id::text,
          'Kullanılmayan reklam Credit iadesi · '||c.name
        );
      end if;
    end if;
  end if;

  update public.ad_campaigns
  set status='cancelled',
      spent_credits=case when p.billing_model='qualified_click' then spent_credits else greatest(spent_credits,earned_value) end,
      refunded_credits=refunded_credits+refund_value,
      paused_at=null,updated_at=clock_timestamp()
  where id=c.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'ad_campaign_cancelled','ad_campaign',c.id,
    jsonb_build_object('earned_credits',earned_value,'refund_credits',refund_value));
  return refund_value;
end $$;

create or replace function public.admin_advertising_snapshot(p_period text)
returns table(
  campaigns_created bigint,active_campaigns bigint,advertisers bigint,
  budget_credits bigint,charged_credits bigint,spent_credits bigint,refunded_credits bigint,
  impressions bigint,qualified_clicks bigint,connects bigint,offers bigint,applications bigint,
  accepts bigint,transactions bigint
)
language plpgsql stable security definer
set search_path=public
as $$
declare since_at timestamptz;
begin
  if not public.platform_has_permission('advertising.view') then raise exception 'not authorized'; end if;
  since_at:=case
    when p_period='day' then date_trunc('day',clock_timestamp())
    when p_period='month' then date_trunc('month',clock_timestamp())
    when p_period='year' then date_trunc('year',clock_timestamp())
    else '1970-01-01'::timestamptz end;

  return query select
    (select count(*) from public.ad_campaigns c where c.created_at>=since_at),
    (select count(*) from public.ad_campaigns c where c.status='active' and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()),
    (select count(distinct coalesce(c.owner_company_id::text,c.owner_user_id::text)) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.budget_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.charged_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(public.ad_effective_spend(c.id)),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.refunded_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='impression' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='qualified_click' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='connect' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='offer' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='application' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='accept' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='transaction' and e.created_at>=since_at);
end $$;

revoke execute on function public.ad_effective_spend(uuid),public.my_ad_campaign_effective_spend(uuid)
from public,anon,authenticated;
grant execute on function public.my_ad_campaign_effective_spend(uuid) to authenticated;

commit;
