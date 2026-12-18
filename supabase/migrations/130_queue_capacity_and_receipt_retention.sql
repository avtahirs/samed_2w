begin;

create or replace function public.cleanup_system_queue_history()
returns jsonb
language plpgsql security definer
set search_path=public,pgmq
as $$
declare
  resolved_dead_letters integer:=0;
  main_archive integer:=0;
  dead_archive integer:=0;
  registry_rows integer:=0;
  operation_receipts integer:=0;
begin
  delete from pgmq.q_weondu_dead_letter d
  where exists(
    select 1
    from public.system_job_registry j
    where j.id=nullif(d.message->>'job_id','')::uuid
      and j.status<>'manual_review'
  );
  get diagnostics resolved_dead_letters=row_count;

  delete from pgmq.a_weondu_system
  where archived_at<clock_timestamp()-interval '14 days';
  get diagnostics main_archive=row_count;

  delete from pgmq.a_weondu_dead_letter
  where archived_at<clock_timestamp()-interval '90 days';
  get diagnostics dead_archive=row_count;

  delete from public.system_job_registry
  where status in ('completed','cancelled')
    and coalesce(finished_at,updated_at)<clock_timestamp()-interval '30 days';
  get diagnostics registry_rows=row_count;

  delete from public.critical_operation_receipts
  where status='completed'
    and completed_at<clock_timestamp()-interval '90 days';
  get diagnostics operation_receipts=row_count;

  return jsonb_build_object(
    'resolved_dead_letters',resolved_dead_letters,
    'main_archive_deleted',main_archive,
    'dead_archive_deleted',dead_archive,
    'registry_deleted',registry_rows,
    'critical_operation_receipts_deleted',operation_receipts
  );
end $$;

do $$
declare j bigint;
begin
  select jobid into j from cron.job where jobname='weondu-system-queue-worker' limit 1;
  if j is not null then perform cron.unschedule(j); end if;

  perform cron.schedule(
    'weondu-system-queue-worker',
    '10 seconds',
    'select public.dispatch_system_outbox(50); select public.process_system_queue(50);'
  );
end
$$;

commit;
