begin;

alter table public.system_job_registry
  add column if not exists last_attempt_duration_ms integer
  check(last_attempt_duration_ms is null or last_attempt_duration_ms>=0);

create or replace function public.capture_system_job_duration()
returns trigger
language plpgsql
set search_path=public
as $$
begin
  if old.status='processing'
     and new.status in ('completed','retry','manual_review')
     and old.locked_at is not null
  then
    new.last_attempt_duration_ms:=greatest(
      0,
      round(1000*extract(epoch from (clock_timestamp()-old.locked_at)))::integer
    );
  end if;
  return new;
end $$;

drop trigger if exists trg_capture_system_job_duration on public.system_job_registry;
create trigger trg_capture_system_job_duration
before update of status on public.system_job_registry
for each row execute function public.capture_system_job_duration();

create or replace function public.admin_queue_type_metrics()
returns table(
  job_type text,
  queued bigint,
  retrying bigint,
  manual_review bigint,
  completed_24h bigint,
  avg_duration_ms numeric,
  max_duration_ms integer
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.platform_has_permission('queue.view')
  then raise exception 'not authorized'; end if;

  return query
  select
    j.job_type,
    count(*) filter(where j.status='queued'),
    count(*) filter(where j.status='retry'),
    count(*) filter(where j.status='manual_review'),
    count(*) filter(
      where j.status='completed'
        and j.finished_at>=clock_timestamp()-interval '24 hours'
    ),
    round(avg(j.last_attempt_duration_ms) filter(
      where j.status='completed'
        and j.finished_at>=clock_timestamp()-interval '24 hours'
    ),1),
    max(j.last_attempt_duration_ms) filter(
      where j.status='completed'
        and j.finished_at>=clock_timestamp()-interval '24 hours'
    )
  from public.system_job_registry j
  group by j.job_type
  order by
    count(*) filter(where j.status='manual_review') desc,
    count(*) filter(where j.status='retry') desc,
    j.job_type;
end $$;

revoke execute on function public.admin_queue_type_metrics()
from public,anon,authenticated;
grant execute on function public.admin_queue_type_metrics()
to authenticated;

commit;
