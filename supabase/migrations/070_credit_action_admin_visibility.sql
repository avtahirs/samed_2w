begin;

drop policy if exists billing_action_catalog_public_read on public.billing_action_catalog;
create policy billing_action_catalog_public_read on public.billing_action_catalog
for select using(
  is_active
  or public.is_admin()
);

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
  select * into cat from public.billing_action_catalog where action_code=p_action;
  if cat.action_code is null then raise exception 'unknown credit action'; end if;

  select * into a from public.company_billing_accounts where company_id=p_company;
  select coalesce(w.balance_credits,0) into balance_value
  from (select p_company as company_id) z
  left join public.company_credit_wallets w on w.company_id=z.company_id;

  plan_value:=coalesce(a.plan_code,case when coalesce(s.mode,'early_access')='early_access' then 'early_access' else 'unconfigured' end);

  if not cat.is_active then
    charge_value:=0; reason_value:='action_inactive';
  elsif coalesce(s.mode,'early_access')='early_access' then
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

  select * into cat from public.billing_action_catalog where action_code=p_action;
  if cat.action_code is null then raise exception 'unknown credit action'; end if;

  if not cat.is_active then
    return 0;
  end if;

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

revoke execute on function public.consume_company_credits(uuid,uuid,text,text,text,text,jsonb) from public,anon,authenticated;

commit;
