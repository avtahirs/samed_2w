begin;

create table if not exists public.platform_admin_members(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  permissions text[] not null default '{}',
  active boolean not null default true,
  expires_at timestamptz,
  note text,
  assigned_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint platform_admin_permissions_nonempty check(cardinality(permissions)>=1),
  constraint platform_admin_note_len check(note is null or char_length(note)<=1000)
);
create index if not exists platform_admin_members_active_idx
  on public.platform_admin_members(active,expires_at);

alter table public.platform_admin_members enable row level security;
revoke all on public.platform_admin_members from anon,authenticated;
grant select on public.platform_admin_members to authenticated;

create or replace function public.platform_owner()
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.profiles p
    where p.id=auth.uid() and p.role='admin' and p.is_active
  )
$$;

create or replace function public.platform_has_permission(p_permission text)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare perms text[];
declare is_active boolean;
declare expiry timestamptz;
declare manage_code text;
begin
  if auth.uid() is null then return false; end if;
  if public.platform_owner() then return true; end if;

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

  if p_permission='reports.view' and ('reports.financial'=any(coalesce(perms,'{}'::text[])) or 'reports.manage'=any(coalesce(perms,'{}'::text[]))) then return true; end if;
  if p_permission='reports.financial' and 'reports.manage'=any(coalesce(perms,'{}'::text[])) then return true; end if;
  if p_permission='messages.view' and 'messages.reply'=any(coalesce(perms,'{}'::text[])) then return true; end if;

  return false;
end $$;

create or replace function public.platform_has_any_permission(p_permissions text[])
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.platform_owner()
    or exists(select 1 from unnest(coalesce(p_permissions,'{}'::text[])) x where public.platform_has_permission(x))
$$;

create or replace function public.current_platform_admin_access()
returns table(
  is_owner boolean,
  is_delegate boolean,
  permissions text[],
  expires_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare m public.platform_admin_members;
begin
  if auth.uid() is null then
    return query select false,false,'{}'::text[],null::timestamptz;
    return;
  end if;

  if public.platform_owner() then
    return query select true,false,array['*']::text[],null::timestamptz;
    return;
  end if;

  select * into m from public.platform_admin_members where user_id=auth.uid();
  if m.user_id is not null and m.active and (m.expires_at is null or m.expires_at>clock_timestamp())
     and exists(select 1 from public.profiles p where p.id=m.user_id and p.is_active)
  then
    return query select false,true,m.permissions,m.expires_at;
  else
    return query select false,false,'{}'::text[],m.expires_at;
  end if;
end $$;

drop policy if exists platform_admin_members_owner_read on public.platform_admin_members;
create policy platform_admin_members_owner_read on public.platform_admin_members
for select to authenticated using(public.platform_owner());

create or replace function public.owner_set_platform_admin_access(
  p_user uuid,
  p_permissions text[],
  p_active boolean,
  p_expires_at timestamptz,
  p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'reports.view','reports.financial','reports.manage',
    'billing.view','billing.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'audit.view',
    'trade.view','trade.manage',
    'operations.view','operations.manage',
    'system.view','system.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active) then raise exception 'active user required'; end if;
  if exists(select 1 from public.profiles where id=p_user and role='admin') then raise exception 'owner accounts are not delegated accounts'; end if;
  if cardinality(coalesce(p_permissions,'{}'::text[]))<1 then raise exception 'at least one permission required'; end if;
  if exists(select 1 from unnest(p_permissions) x where not (x=any(allowed))) then raise exception 'invalid platform permission'; end if;
  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active then raise exception 'active access expiry must be in the future'; end if;
  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;

  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(p_user,array(select distinct x from unnest(p_permissions) x order by x),p_active,p_expires_at,nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp())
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
    'new_permissions',to_jsonb(p_permissions),
    'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at
  ));
end $$;

revoke execute on function public.platform_owner(),public.platform_has_permission(text),
  public.platform_has_any_permission(text[]),public.current_platform_admin_access(),
  public.owner_set_platform_admin_access(uuid,text[],boolean,timestamptz,text)
from public,anon,authenticated;

grant execute on function public.current_platform_admin_access() to authenticated;
grant execute on function public.owner_set_platform_admin_access(uuid,text[],boolean,timestamptz,text) to authenticated;

-- Supplemental read policies for delegated administrators.
drop policy if exists profiles_platform_admin_read on public.profiles;
create policy profiles_platform_admin_read on public.profiles for select to authenticated using(
  public.platform_has_any_permission(array['users.view','messages.view','approvals.view','reports.view','billing.view'])
);

drop policy if exists companies_platform_admin_read on public.companies;
create policy companies_platform_admin_read on public.companies for select to authenticated using(
  public.platform_has_any_permission(array['dashboard.view','approvals.view','reports.view','billing.view','compliance.view','messages.view','trade.view','operations.view'])
);

drop policy if exists service_providers_platform_admin_read on public.service_providers;
create policy service_providers_platform_admin_read on public.service_providers for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists provider_documents_platform_admin_read on public.provider_documents;
create policy provider_documents_platform_admin_read on public.provider_documents for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists provider_module_capabilities_platform_admin_read on public.provider_module_capabilities;
create policy provider_module_capabilities_platform_admin_read on public.provider_module_capabilities for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists user_identity_checks_platform_admin_read on public.user_identity_checks;
create policy user_identity_checks_platform_admin_read on public.user_identity_checks for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','compliance.view'])
);

drop policy if exists company_compliance_checks_platform_admin_read on public.company_compliance_checks;
create policy company_compliance_checks_platform_admin_read on public.company_compliance_checks for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','compliance.view'])
);

drop policy if exists company_member_authority_checks_platform_admin_read on public.company_member_authority_checks;
create policy company_member_authority_checks_platform_admin_read on public.company_member_authority_checks for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','compliance.view'])
);

drop policy if exists company_category_verifications_platform_admin_read on public.company_category_verifications;
create policy company_category_verifications_platform_admin_read on public.company_category_verifications for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','compliance.view'])
);

drop policy if exists transaction_cases_platform_admin_read on public.transaction_cases;
create policy transaction_cases_platform_admin_read on public.transaction_cases for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists transaction_case_events_platform_admin_read on public.transaction_case_events;
create policy transaction_case_events_platform_admin_read on public.transaction_case_events for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists support_cases_platform_admin_read on public.support_cases;
create policy support_cases_platform_admin_read on public.support_cases for select to authenticated using(
  public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists billing_settings_platform_admin_read on public.billing_settings;
create policy billing_settings_platform_admin_read on public.billing_settings for select to authenticated using(
  public.platform_has_any_permission(array['billing.view','reports.financial'])
);

drop policy if exists billing_action_catalog_platform_admin_read on public.billing_action_catalog;
create policy billing_action_catalog_platform_admin_read on public.billing_action_catalog for select to authenticated using(
  public.platform_has_permission('billing.view')
);

drop policy if exists company_billing_accounts_platform_admin_read on public.company_billing_accounts;
create policy company_billing_accounts_platform_admin_read on public.company_billing_accounts for select to authenticated using(
  public.platform_has_any_permission(array['billing.view','reports.financial'])
);

drop policy if exists company_credit_wallets_platform_admin_read on public.company_credit_wallets;
create policy company_credit_wallets_platform_admin_read on public.company_credit_wallets for select to authenticated using(
  public.platform_has_any_permission(array['billing.view','reports.financial'])
);

drop policy if exists company_credit_usage_events_platform_admin_read on public.company_credit_usage_events;
create policy company_credit_usage_events_platform_admin_read on public.company_credit_usage_events for select to authenticated using(
  public.platform_has_any_permission(array['billing.view','reports.view'])
);

drop policy if exists company_credit_ledger_platform_admin_read on public.company_credit_ledger;
create policy company_credit_ledger_platform_admin_read on public.company_credit_ledger for select to authenticated using(
  public.platform_has_any_permission(array['billing.view','reports.financial'])
);

drop policy if exists billing_subscription_events_platform_admin_read on public.billing_subscription_events;
create policy billing_subscription_events_platform_admin_read on public.billing_subscription_events for select to authenticated using(
  public.platform_has_permission('reports.financial')
);

drop policy if exists platform_revenue_events_platform_admin_read on public.platform_revenue_events;
create policy platform_revenue_events_platform_admin_read on public.platform_revenue_events for select to authenticated using(
  public.platform_has_permission('reports.financial')
);

drop policy if exists audit_logs_platform_admin_read on public.audit_logs;
create policy audit_logs_platform_admin_read on public.audit_logs for select to authenticated using(
  public.platform_has_permission('audit.view')
);

drop policy if exists platform_runtime_settings_platform_admin_read on public.platform_runtime_settings;
create policy platform_runtime_settings_platform_admin_read on public.platform_runtime_settings for select to authenticated using(
  public.platform_has_permission('system.view')
);

drop policy if exists pilot_invites_platform_admin_read on public.pilot_invites;
create policy pilot_invites_platform_admin_read on public.pilot_invites for select to authenticated using(
  public.platform_has_any_permission(array['users.view','system.view'])
);

drop policy if exists admin_message_threads_delegate_read on public.admin_message_threads;
create policy admin_message_threads_delegate_read on public.admin_message_threads for select to authenticated using(
  public.platform_has_permission('messages.view')
);

drop policy if exists admin_message_entries_delegate_read on public.admin_message_entries;
create policy admin_message_entries_delegate_read on public.admin_message_entries for select to authenticated using(
  public.platform_has_permission('messages.view')
);

drop policy if exists market_posts_platform_admin_read on public.market_posts;
create policy market_posts_platform_admin_read on public.market_posts for select to authenticated using(
  public.platform_has_permission('trade.view')
);

drop policy if exists trade_data_sources_platform_admin_read on public.trade_data_sources;
create policy trade_data_sources_platform_admin_read on public.trade_data_sources for select to authenticated using(
  public.platform_has_permission('trade.view')
);

drop policy if exists company_trade_signals_platform_admin_read on public.company_trade_signals;
create policy company_trade_signals_platform_admin_read on public.company_trade_signals for select to authenticated using(
  public.platform_has_permission('trade.view')
);

drop policy if exists transfer_listings_platform_admin_read on public.transfer_listings;
create policy transfer_listings_platform_admin_read on public.transfer_listings for select to authenticated using(
  public.platform_has_permission('trade.view')
);

drop policy if exists repair_requests_platform_admin_read on public.repair_requests;
create policy repair_requests_platform_admin_read on public.repair_requests for select to authenticated using(
  public.platform_has_any_permission(array['operations.view','reports.financial'])
);

drop policy if exists transactions_platform_admin_read on public.transactions;
create policy transactions_platform_admin_read on public.transactions for select to authenticated using(
  public.platform_has_permission('reports.financial')
);

-- Convert existing admin RPC authorization to granular delegated permissions.
do $$
declare r record;
declare ddl text;
begin
  for r in
    select p.oid,m.permission
    from (values
      ('admin_adjust_company_credits','billing.manage'),
      ('admin_create_pilot_invite','users.manage'),
      ('admin_record_credit_purchase','reports.manage'),
      ('admin_record_manual_transaction','reports.manage'),
      ('admin_record_other_revenue','reports.manage'),
      ('admin_record_subscription_payment','reports.manage'),
      ('admin_reply_message_thread','messages.reply'),
      ('admin_reporting_snapshot','reports.financial'),
      ('admin_resolve_transaction_case','approvals.manage'),
      ('admin_review_transfer_listing','trade.manage'),
      ('admin_set_billing_mode','billing.manage'),
      ('admin_set_company_billing_plan','billing.manage'),
      ('admin_set_market_post_status','trade.manage'),
      ('admin_set_message_thread_status','messages.reply'),
      ('admin_set_pilot_invite_active','users.manage'),
      ('admin_set_provider_document_status','approvals.manage'),
      ('admin_set_provider_rental_enabled','approvals.manage'),
      ('admin_set_provider_status','approvals.manage'),
      ('admin_set_user_active','users.manage'),
      ('admin_update_case','approvals.manage'),
      ('admin_update_credit_action','billing.manage'),
      ('admin_update_pricing_parameters','billing.manage'),
      ('admin_update_runtime_settings','system.manage'),
      ('admin_upsert_category_verification','compliance.manage'),
      ('admin_upsert_company_compliance_check','compliance.manage'),
      ('admin_upsert_company_member_authority','compliance.manage'),
      ('admin_upsert_company_trade_signal','trade.manage'),
      ('admin_upsert_company_verification','compliance.manage'),
      ('admin_upsert_trade_data_source','trade.manage'),
      ('admin_upsert_user_identity_check','compliance.manage')
    ) as m(function_name,permission)
    join pg_proc p on p.proname=m.function_name
    join pg_namespace n on n.oid=p.pronamespace and n.nspname='public'
  loop
    ddl:=pg_get_functiondef(r.oid);
    ddl:=replace(ddl,'public.is_admin()','public.platform_has_permission('''||r.permission||''')');
    execute ddl;
  end loop;
end $$;

-- Keep delegation itself owner-only.
revoke execute on function public.platform_owner(),public.platform_has_permission(text),public.platform_has_any_permission(text[]) from public,anon,authenticated;

commit;
