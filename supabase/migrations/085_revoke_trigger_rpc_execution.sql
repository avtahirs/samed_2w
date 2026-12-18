begin;

-- Trigger-only SECURITY DEFINER helpers must not be callable through PostgREST RPC.
-- Existing triggers continue to invoke these functions internally.
revoke execute on function public.log_company_billing_account_event() from public,anon,authenticated;
revoke execute on function public.sync_transaction_platform_revenue() from public,anon,authenticated;

commit;
