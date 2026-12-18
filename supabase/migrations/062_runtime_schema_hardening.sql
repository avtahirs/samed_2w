begin;

-- Runtime hardening after staging schema synchronization.

drop policy if exists sourcing_project_access_read on public.sourcing_project_access;
create policy sourcing_project_access_read on public.sourcing_project_access
for select to authenticated using(
  user_id=auth.uid()
  or public.sourcing_project_user_has_permission(project_id,auth.uid(),'manage_access')
);

-- Trigger/helper SECURITY DEFINER functions are not public RPC endpoints.
revoke execute on function public.company_internal_approval_members() from anon;
revoke execute on function public.enforce_market_post_create_permission() from anon,authenticated;
revoke execute on function public.enforce_market_response_permission() from anon,authenticated;
revoke execute on function public.enforce_transaction_completion_permission() from anon,authenticated;
revoke execute on function public.enforce_transaction_pre_room_trust() from anon,authenticated;
revoke execute on function public.trigger_market_saved_search_alerts() from anon,authenticated;

commit;
