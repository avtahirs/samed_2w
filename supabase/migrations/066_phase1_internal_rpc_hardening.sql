begin;

-- Faz 1 final security hardening:
-- internal trigger/helper SECURITY DEFINER functions must not be public RPC endpoints.

revoke execute on function public.company_internal_approval_members() from public,anon;

revoke execute on function public.enforce_market_post_create_permission() from public,anon,authenticated;
revoke execute on function public.enforce_market_response_permission() from public,anon,authenticated;
revoke execute on function public.enforce_transaction_completion_permission() from public,anon,authenticated;
revoke execute on function public.enforce_transaction_pre_room_trust() from public,anon,authenticated;
revoke execute on function public.trigger_market_saved_search_alerts() from public,anon,authenticated;

commit;
