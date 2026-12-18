begin;

-- Read-only visibility for delegated service/operations administrators.
drop policy if exists repair_requests_platform_operations_read on public.repair_requests;
create policy repair_requests_platform_operations_read on public.repair_requests
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists devices_platform_operations_read on public.devices;
create policy devices_platform_operations_read on public.devices
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists repair_jobs_platform_operations_read on public.repair_jobs;
create policy repair_jobs_platform_operations_read on public.repair_jobs
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists job_status_history_platform_operations_read on public.job_status_history;
create policy job_status_history_platform_operations_read on public.job_status_history
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists messages_platform_operations_read on public.messages;
create policy messages_platform_operations_read on public.messages
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists messages_platform_operations_insert on public.messages;
create policy messages_platform_operations_insert on public.messages
for insert to authenticated with check(
  public.platform_has_permission('operations.manage') and sender_id=auth.uid()
);

drop policy if exists request_matches_platform_operations_read on public.request_matches;
create policy request_matches_platform_operations_read on public.request_matches
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists quotes_platform_operations_read on public.quotes;
create policy quotes_platform_operations_read on public.quotes
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists request_media_platform_operations_read on public.request_media;
create policy request_media_platform_operations_read on public.request_media
for select to authenticated using(public.platform_has_permission('operations.view'));

drop policy if exists test_reports_platform_operations_read on public.test_reports;
create policy test_reports_platform_operations_read on public.test_reports
for select to authenticated using(public.platform_has_permission('operations.view'));

-- Selected service-operation RPCs accept delegated operations.manage authority.
do $$
declare r record;
declare ddl text;
begin
  for r in
    select p.oid
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.proname in (
        'match_request_to_providers',
        'set_repair_status',
        'submit_diagnosis_and_final_price',
        'set_work_performed',
        'add_test_report'
      )
  loop
    ddl:=pg_get_functiondef(r.oid);
    ddl:=replace(ddl,'public.is_admin()','public.platform_has_permission(''operations.manage'')');
    execute ddl;
  end loop;
end $$;

-- Delegated platform administrators may read controlled evidence through signed URLs.
drop policy if exists provider_docs_platform_admin_read on storage.objects;
create policy provider_docs_platform_admin_read on storage.objects
for select to authenticated using(
  bucket_id='provider-docs'
  and public.platform_has_any_permission(array['approvals.view','operations.view'])
);

drop policy if exists request_media_platform_admin_read on storage.objects;
create policy request_media_platform_admin_read on storage.objects
for select to authenticated using(
  bucket_id='request-media'
  and public.platform_has_permission('operations.view')
);

commit;
