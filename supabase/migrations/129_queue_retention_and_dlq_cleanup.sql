begin;

create or replace function public.clear_system_dead_letter(p_job uuid)
returns integer
language plpgsql security definer
set search_path=public,pgmq
as $$
declare
  deleted_count integer:=0;
begin
  delete from pgmq.q_weondu_dead_letter
  where nullif(message->>'job_id','')::uuid=p_job;
  get diagnostics deleted_count=row_count;
  return deleted_count;
end $$;

create or replace function public.admin_retry_system_job(p_job uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare j public.system_job_registry;
begin
  if not public.platform_has_permission('queue.manage')
  then raise exception 'not authorized'; end if;

  select * into j from public.system_job_registry where id=p_job for update;
  if j.id is null then raise exception 'job not found'; end if;
  if j.status not in ('manual_review','retry')
  then raise exception 'job is not retryable'; end if;

  perform public.clear_system_dead_letter(j.id);

  update public.system_job_registry
  set status='queued',
      attempts=0,
      available_at=clock_timestamp(),
      queue_message_sent_at=null,
      locked_at=null,
      finished_at=null,
      last_error=null,
      updated_at=clock_timestamp()
  where id=j.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'system_job_retried','system_job',j.id,
    jsonb_build_object('job_type',j.job_type));
end $$;

create or replace function public.admin_cancel_system_job(p_job uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare j public.system_job_registry;
begin
  if not public.platform_has_permission('queue.manage')
  then raise exception 'not authorized'; end if;

  select * into j from public.system_job_registry where id=p_job for update;
  if j.id is null then raise exception 'job not found'; end if;
  if j.status not in ('queued','retry','manual_review')
  then raise exception 'job cannot be cancelled'; end if;

  perform public.clear_system_dead_letter(j.id);

  update public.system_job_registry
  set status='cancelled',
      queue_message_sent_at=null,
      locked_at=null,
      finished_at=clock_timestamp(),
      updated_at=clock_timestamp()
  where id=j.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'system_job_cancelled','system_job',j.id,
    jsonb_build_object('job_type',j.job_type));
end $$;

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

  return jsonb_build_object(
    'resolved_dead_letters',resolved_dead_letters,
    'main_archive_deleted',main_archive,
    'dead_archive_deleted',dead_archive,
    'registry_deleted',registry_rows
  );
end $$;

do $$
declare j bigint;
begin
  select jobid into j from cron.job where jobname='weondu-system-queue-cleanup' limit 1;
  if j is not null then perform cron.unschedule(j); end if;

  perform cron.schedule(
    'weondu-system-queue-cleanup',
    '40 3 * * *',
    'select public.cleanup_system_queue_history();'
  );
end
$$;

revoke execute on function
  public.clear_system_dead_letter(uuid),
  public.cleanup_system_queue_history()
from public,anon,authenticated;

commit;
