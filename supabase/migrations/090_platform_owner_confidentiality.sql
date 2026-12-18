begin;

-- 1) Existing delegated managers: strip owner-only permissions immediately.
update public.platform_admin_members m
set permissions=coalesce((
  select array_agg(x order by x)
  from unnest(coalesce(m.permissions,'{}'::text[])) x
  where x=any(array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'trade.view','trade.manage'
  ])
),'{}'::text[]),
active=case
  when cardinality(coalesce((
    select array_agg(x)
    from unnest(coalesce(m.permissions,'{}'::text[])) x
    where x=any(array[
      'dashboard.view',
      'approvals.view','approvals.manage',
      'users.view','users.manage',
      'compliance.view','compliance.manage',
      'messages.view','messages.reply',
      'trade.view','trade.manage'
    ])
  ),'{}'::text[]))=0 then false
  else m.active
end,
updated_at=clock_timestamp();

-- 2) Defense in depth: owner-only permission codes can never be delegated,
-- even if a stale permission somehow remains in a row.
create or replace function public.platform_has_permission(p_permission text)
returns boolean
language plpgsql
stable security definer
set search_path=public
as $$
declare perms text[];
declare is_active boolean;
declare expiry timestamptz;
declare manage_code text;
begin
  if auth.uid() is null then return false; end if;
  if coalesce(auth.jwt()->>'aal','')<>'aal2' then return false; end if;

  if public.platform_owner() then return true; end if;

  if p_permission like 'reports.%'
     or p_permission like 'billing.%'
     or p_permission like 'system.%'
     or p_permission like 'operations.%'
     or p_permission='audit.view'
  then
    return false;
  end if;

  select m.permissions,m.active,m.expires_at
  into perms,is_active,expiry
  from public.platform_admin_members m
  join public.profiles p on p.id=m.user_id and p.is_active
  where m.user_id=auth.uid();

  if not coalesce(is_active,false) or (expiry is not null and expiry<=clock_timestamp()) then
    return false;
  end if;

  if p_permission=any(coalesce(perms,'{}'::text[])) then return true; end if;

  if p_permission like '%.view' then
    manage_code:=replace(p_permission,'.view','.manage');
    if manage_code=any(coalesce(perms,'{}'::text[])) then return true; end if;
  end if;

  if p_permission='messages.view' and 'messages.reply'=any(coalesce(perms,'{}'::text[])) then return true; end if;

  return false;
end $$;

-- 3) Owner is the only principal allowed to assign delegated permissions.
create or replace function public.owner_set_platform_admin_access(
  p_user uuid,
  p_permissions text[],
  p_active boolean,
  p_expires_at timestamptz,
  p_note text
) returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'trade.view','trade.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;

  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active)
  then raise exception 'active user required'; end if;

  if p_active and cardinality(coalesce(p_permissions,'{}'::text[]))<1
  then raise exception 'at least one permission required'; end if;

  if exists(
    select 1 from unnest(coalesce(p_permissions,'{}'::text[])) x
    where not (x=any(allowed))
  ) then raise exception 'invalid platform permission'; end if;

  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active
  then raise exception 'active access expiry must be in the future'; end if;

  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;

  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(
    p_user,
    array(select distinct x from unnest(coalesce(p_permissions,'{}'::text[])) x order by x),
    p_active,
    p_expires_at,
    nullif(trim(coalesce(p_note,'')),''),
    auth.uid(),
    clock_timestamp()
  )
  on conflict(user_id) do update set
    permissions=excluded.permissions,
    active=excluded.active,
    expires_at=excluded.expires_at,
    note=excluded.note,
    assigned_by=auth.uid(),
    updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),
    'new_permissions',to_jsonb(coalesce(p_permissions,'{}'::text[])),
    'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at
  ));
end $$;

-- 4) Owner-only audit visibility.
drop policy if exists audit_logs_platform_admin_read on public.audit_logs;
drop policy if exists audit_read on public.audit_logs;
drop policy if exists audit_logs_owner_read on public.audit_logs;
create policy audit_logs_owner_read on public.audit_logs
for select to authenticated
using(public.platform_owner());

-- 5) Owner-only platform pricing / finance visibility.
drop policy if exists billing_settings_platform_admin_read on public.billing_settings;
drop policy if exists billing_settings_admin_read on public.billing_settings;
drop policy if exists billing_settings_owner_read on public.billing_settings;
create policy billing_settings_owner_read on public.billing_settings
for select to authenticated
using(public.platform_owner());

drop policy if exists billing_subscription_events_platform_admin_read on public.billing_subscription_events;
drop policy if exists billing_subscription_events_admin_read on public.billing_subscription_events;
drop policy if exists billing_subscription_events_owner_read on public.billing_subscription_events;
create policy billing_subscription_events_owner_read on public.billing_subscription_events
for select to authenticated
using(public.platform_owner());

drop policy if exists platform_revenue_events_platform_admin_read on public.platform_revenue_events;
drop policy if exists platform_revenue_events_admin_read on public.platform_revenue_events;
drop policy if exists platform_revenue_events_owner_read on public.platform_revenue_events;
create policy platform_revenue_events_owner_read on public.platform_revenue_events
for select to authenticated
using(public.platform_owner());

drop policy if exists company_credit_wallets_platform_admin_read on public.company_credit_wallets;
drop policy if exists company_credit_wallets_read on public.company_credit_wallets;
drop policy if exists company_credit_wallets_owner_read on public.company_credit_wallets;
drop policy if exists company_credit_wallets_company_read on public.company_credit_wallets;
create policy company_credit_wallets_owner_read on public.company_credit_wallets
for select to authenticated
using(public.platform_owner());
create policy company_credit_wallets_company_read on public.company_credit_wallets
for select to authenticated
using(company_id=public.current_company_id() and public.current_company_has_permission('billing.view'));

drop policy if exists company_credit_ledger_platform_admin_read on public.company_credit_ledger;
drop policy if exists company_credit_ledger_read on public.company_credit_ledger;
drop policy if exists company_credit_ledger_owner_read on public.company_credit_ledger;
drop policy if exists company_credit_ledger_company_read on public.company_credit_ledger;
create policy company_credit_ledger_owner_read on public.company_credit_ledger
for select to authenticated
using(public.platform_owner());
create policy company_credit_ledger_company_read on public.company_credit_ledger
for select to authenticated
using(company_id=public.current_company_id() and public.current_company_has_permission('billing.view'));

drop policy if exists company_credit_usage_events_platform_admin_read on public.company_credit_usage_events;
drop policy if exists company_credit_usage_read on public.company_credit_usage_events;
drop policy if exists company_credit_usage_events_owner_read on public.company_credit_usage_events;
drop policy if exists company_credit_usage_events_company_read on public.company_credit_usage_events;
create policy company_credit_usage_events_owner_read on public.company_credit_usage_events
for select to authenticated
using(public.platform_owner());
create policy company_credit_usage_events_company_read on public.company_credit_usage_events
for select to authenticated
using(company_id=public.current_company_id() and public.current_company_has_permission('billing.view'));

drop policy if exists company_billing_accounts_platform_admin_read on public.company_billing_accounts;
drop policy if exists company_billing_accounts_read on public.company_billing_accounts;
drop policy if exists company_billing_accounts_owner_read on public.company_billing_accounts;
drop policy if exists company_billing_accounts_company_read on public.company_billing_accounts;
create policy company_billing_accounts_owner_read on public.company_billing_accounts
for select to authenticated
using(public.platform_owner());
create policy company_billing_accounts_company_read on public.company_billing_accounts
for select to authenticated
using(company_id=public.current_company_id() and public.current_company_has_permission('billing.view'));

-- Price catalog can remain publicly readable only for active customer-facing rows;
-- full catalog visibility is owner-only.
drop policy if exists billing_action_catalog_platform_admin_read on public.billing_action_catalog;
drop policy if exists billing_action_catalog_public_read on public.billing_action_catalog;
drop policy if exists billing_action_catalog_owner_read on public.billing_action_catalog;
drop policy if exists billing_action_catalog_public_active_read on public.billing_action_catalog;
create policy billing_action_catalog_owner_read on public.billing_action_catalog
for select to authenticated
using(public.platform_owner());
create policy billing_action_catalog_public_active_read on public.billing_action_catalog
for select to authenticated
using(is_active);

-- 6) Platform runtime configuration is owner-only.
drop policy if exists platform_runtime_admin_read on public.platform_runtime_settings;
drop policy if exists platform_runtime_settings_platform_admin_read on public.platform_runtime_settings;
drop policy if exists platform_runtime_settings_owner_read on public.platform_runtime_settings;
create policy platform_runtime_settings_owner_read on public.platform_runtime_settings
for select to authenticated
using(public.platform_owner());

commit;
