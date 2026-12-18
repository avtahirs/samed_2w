begin;

create or replace function public.record_platform_admin_login()
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  if not (public.platform_owner() or public.platform_has_any_permission(array[
    'dashboard.view','approvals.view','reports.view','billing.view','users.view',
    'compliance.view','messages.view','audit.view','trade.view','operations.view','system.view'
  ])) then
    raise exception 'management access required';
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_login','platform_admin',auth.uid(),jsonb_build_object('source','admin_entry'));
end $$;

revoke execute on function public.record_platform_admin_login() from public,anon;
grant execute on function public.record_platform_admin_login() to authenticated;

commit;
