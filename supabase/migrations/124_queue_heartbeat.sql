begin;

create table if not exists public.system_queue_heartbeat(
  id integer primary key check(id=1),
  last_enqueued_at timestamptz,
  last_completed_at timestamptz,
  last_job_id uuid,
  last_latency_ms integer,
  updated_at timestamptz not null default now()
);

insert into public.system_queue_heartbeat(id)
values(1)
on conflict(id) do nothing;

alter table public.system_queue_heartbeat enable row level security;
revoke all on public.system_queue_heartbeat from anon,authenticated;
grant select on public.system_queue_heartbeat to authenticated;

drop policy if exists system_queue_heartbeat_read on public.system_queue_heartbeat;
create policy system_queue_heartbeat_read on public.system_queue_heartbeat
for select to authenticated using(public.platform_has_permission('queue.view'));

alter table public.system_job_registry
  drop constraint if exists system_job_registry_job_type_check;
alter table public.system_job_registry
  add constraint system_job_registry_job_type_check
  check(job_type in (
    'notification.create',
    'opportunity.match',
    'opportunity.digest',
    'system.heartbeat',
    'ad.attribution.direct',
    'ad.attribution.market_accept',
    'ad.attribution.market_transaction',
    'ad.attribution.work_accept'
  ));

create or replace function public.enqueue_internal_system_job(
  p_job_type text,
  p_payload jsonb,
  p_idempotency_key text,
  p_actor uuid default null,
  p_company uuid default null,
  p_max_attempts integer default 5
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_id uuid;
begin
  if p_job_type not in (
    'notification.create','opportunity.match','opportunity.digest','system.heartbeat',
    'ad.attribution.direct','ad.attribution.market_accept',
    'ad.attribution.market_transaction','ad.attribution.work_accept'
  ) then raise exception 'unsupported job type'; end if;

  if p_payload is null or jsonb_typeof(p_payload)<>'object'
  then raise exception 'invalid job payload'; end if;

  if char_length(trim(coalesce(p_idempotency_key,''))) not between 8 and 180
  then raise exception 'invalid idempotency key'; end if;

  if p_max_attempts not between 1 and 10
  then raise exception 'invalid max attempts'; end if;

  insert into public.system_job_registry(
    job_type,actor_user_id,company_id,idempotency_key,payload,max_attempts,queue_message_sent_at
  ) values(
    p_job_type,p_actor,p_company,trim(p_idempotency_key),p_payload,p_max_attempts,null
  )
  on conflict(idempotency_key) do update
  set updated_at=public.system_job_registry.updated_at
  returning id into v_id;

  return v_id;
end $$;

create or replace function public.enqueue_system_queue_heartbeat()
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_id uuid;
  v_now timestamptz:=clock_timestamp();
begin
  v_id:=public.enqueue_internal_system_job(
    'system.heartbeat',
    jsonb_build_object('enqueued_at',v_now),
    'system-heartbeat:'||to_char(v_now,'YYYYMMDDHH24MI'),
    null,null,3
  );

  update public.system_queue_heartbeat
  set last_enqueued_at=v_now,last_job_id=v_id,updated_at=v_now
  where id=1;

  return v_id;
end $$;

do $$
declare j bigint;
begin
  select jobid into j from cron.job where jobname='weondu-system-queue-heartbeat' limit 1;
  if j is not null then perform cron.unschedule(j); end if;

  perform cron.schedule(
    'weondu-system-queue-heartbeat',
    '* * * * *',
    'select public.enqueue_system_queue_heartbeat();'
  );
end
$$;

revoke execute on function public.enqueue_system_queue_heartbeat()
from public,anon,authenticated;

commit;
