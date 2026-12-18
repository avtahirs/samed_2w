begin;

-- Sensitive Platform Owner reads require both explicit ownership and MFA AAL2.
drop policy if exists audit_logs_owner_read on public.audit_logs;
create policy audit_logs_owner_read on public.audit_logs
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists billing_settings_owner_read on public.billing_settings;
create policy billing_settings_owner_read on public.billing_settings
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists billing_subscription_events_owner_read on public.billing_subscription_events;
create policy billing_subscription_events_owner_read on public.billing_subscription_events
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists platform_revenue_events_owner_read on public.platform_revenue_events;
create policy platform_revenue_events_owner_read on public.platform_revenue_events
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists company_credit_wallets_owner_read on public.company_credit_wallets;
create policy company_credit_wallets_owner_read on public.company_credit_wallets
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists company_credit_ledger_owner_read on public.company_credit_ledger;
create policy company_credit_ledger_owner_read on public.company_credit_ledger
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists company_credit_usage_events_owner_read on public.company_credit_usage_events;
create policy company_credit_usage_events_owner_read on public.company_credit_usage_events
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists company_billing_accounts_owner_read on public.company_billing_accounts;
create policy company_billing_accounts_owner_read on public.company_billing_accounts
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists billing_action_catalog_owner_read on public.billing_action_catalog;
create policy billing_action_catalog_owner_read on public.billing_action_catalog
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists platform_runtime_settings_owner_read on public.platform_runtime_settings;
create policy platform_runtime_settings_owner_read on public.platform_runtime_settings
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

drop policy if exists platform_admin_access_sessions_owner_read on public.platform_admin_access_sessions;
create policy platform_admin_access_sessions_owner_read on public.platform_admin_access_sessions
for select to authenticated
using(public.platform_owner() and coalesce(auth.jwt()->>'aal','')='aal2');

commit;