begin;

drop policy if exists system_job_registry_read on public.system_job_registry;
create policy system_job_registry_read on public.system_job_registry
for select to authenticated
using(public.platform_has_permission('queue.view'));

create or replace function public.run_system_queue_cycle()
returns jsonb
language plpgsql security definer
set search_path=public
as $$
declare
  dispatched integer:=0;
  processed_value integer:=0;
  completed_value integer:=0;
  retried_value integer:=0;
  manual_value integer:=0;
  got_lock boolean;
begin
  got_lock:=pg_try_advisory_xact_lock(
    hashtextextended('weondu-system-queue-cycle',0)
  );

  if not got_lock then
    return jsonb_build_object(
      'status','overlap_skipped',
      'dispatched',0,
      'processed',0,
      'completed',0,
      'retried',0,
      'manual_review',0
    );
  end if;

  dispatched:=public.dispatch_system_outbox(50);

  select q.processed,q.completed,q.retried,q.manual_review
  into processed_value,completed_value,retried_value,manual_value
  from public.process_system_queue(50) q;

  return jsonb_build_object(
    'status','completed',
    'dispatched',coalesce(dispatched,0),
    'processed',coalesce(processed_value,0),
    'completed',coalesce(completed_value,0),
    'retried',coalesce(retried_value,0),
    'manual_review',coalesce(manual_value,0)
  );
end $$;

do $$
declare j bigint;
begin
  select jobid into j
  from cron.job
  where jobname='weondu-system-queue-worker'
  limit 1;

  if j is not null then
    perform cron.unschedule(j);
  end if;

  perform cron.schedule(
    'weondu-system-queue-worker',
    '10 seconds',
    'select public.run_system_queue_cycle();'
  );
end
$$;

revoke execute on function public.run_system_queue_cycle()
from public,anon,authenticated;

commit;
