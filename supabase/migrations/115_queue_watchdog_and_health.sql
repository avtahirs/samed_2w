begin;

create or replace function public.recover_stale_system_jobs()
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  changed integer:=0;
  step_count integer:=0;
begin
  update public.system_job_registry
  set queue_message_sent_at=null,
      updated_at=clock_timestamp()
  where status in ('queued','retry')
    and queue_message_sent_at is not null
    and queue_message_sent_at<clock_timestamp()-interval '5 minutes';
  get diagnostics step_count=row_count;
  changed:=changed+step_count;

  update public.system_job_registry
  set status='retry',
      available_at=clock_timestamp(),
      queue_message_sent_at=null,
      locked_at=null,
      last_error=coalesce(last_error,'')||
        case when coalesce(last_error,'')='' then '' else E'\n' end||
        'Worker heartbeat timeout; automatically recovered.',
      updated_at=clock_timestamp()
  where status='processing'
    and locked_at is not null
    and locked_at<clock_timestamp()-interval '5 minutes';
  get diagnostics step_count=row_count;
  changed:=changed+step_count;

  return changed;
end $$;

drop function if exists public.admin_queue_snapshot();

create function public.admin_queue_snapshot()
returns table(
  queued bigint,
  processing bigint,
  retrying bigint,
  manual_review bigint,
  completed_24h bigint,
  cancelled_24h bigint,
  oldest_wait_seconds bigint,
  total_attempts_24h bigint,
  outbox_pending bigint,
  stale_processing bigint,
  dead_letter_messages bigint
)
language plpgsql stable security definer
set search_path=public,pgmq
as $$
begin
  if not public.platform_has_permission('queue.view')
  then raise exception 'not authorized'; end if;

  return query
  select
    count(*) filter(where status='queued'),
    count(*) filter(where status='processing'),
    count(*) filter(where status='retry'),
    count(*) filter(where status='manual_review'),
    count(*) filter(where status='completed' and finished_at>=clock_timestamp()-interval '24 hours'),
    count(*) filter(where status='cancelled' and updated_at>=clock_timestamp()-interval '24 hours'),
    coalesce(max(extract(epoch from (clock_timestamp()-created_at))) filter(where status in ('queued','retry')),0)::bigint,
    coalesce(sum(attempts) filter(where updated_at>=clock_timestamp()-interval '24 hours'),0)::bigint,
    count(*) filter(where status in ('queued','retry') and queue_message_sent_at is null),
    count(*) filter(where status='processing' and locked_at<clock_timestamp()-interval '5 minutes'),
    coalesce((select queue_length::bigint from pgmq.metrics('weondu_dead_letter')),0)
  from public.system_job_registry;
end $$;

do $$
declare
  existing_job bigint;
begin
  select jobid into existing_job from cron.job where jobname='weondu-system-queue-watchdog' limit 1;
  if existing_job is not null then perform cron.unschedule(existing_job); end if;

  perform cron.schedule(
    'weondu-system-queue-watchdog',
    '* * * * *',
    'select public.recover_stale_system_jobs();'
  );
end $$;

revoke execute on function public.recover_stale_system_jobs()
from public,anon,authenticated;

commit;
