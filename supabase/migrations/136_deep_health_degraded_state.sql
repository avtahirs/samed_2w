begin;

create or replace function public.public_system_health()
returns jsonb
language plpgsql stable security definer
set search_path=public,pgmq
as $$
declare
  heartbeat_age integer;
  worker_ok boolean;
  backlog bigint;
  dlq bigint;
  degraded_value boolean;
begin
  select coalesce(
    extract(epoch from (clock_timestamp()-h.last_completed_at))::integer,
    999999
  )
  into heartbeat_age
  from public.system_queue_heartbeat h
  where h.id=1;

  worker_ok:=coalesce(heartbeat_age,999999)<180;

  select coalesce(m.queue_length,0)
  into backlog
  from pgmq.metrics('weondu_system') m;

  select coalesce(m.queue_length,0)
  into dlq
  from pgmq.metrics('weondu_dead_letter') m;

  degraded_value:=coalesce(dlq,0)>0 or coalesce(backlog,0)>1000;

  return jsonb_build_object(
    'ok',worker_ok,
    'degraded',degraded_value,
    'database',true,
    'queue_worker',worker_ok,
    'queue_backlog',coalesce(backlog,0),
    'manual_attention',coalesce(dlq,0)>0,
    'heartbeat_age_seconds',coalesce(heartbeat_age,999999),
    'checked_at',clock_timestamp()
  );
exception when others then
  return jsonb_build_object(
    'ok',false,
    'degraded',true,
    'database',true,
    'queue_worker',false,
    'queue_backlog',null,
    'manual_attention',true,
    'checked_at',clock_timestamp()
  );
end $$;

commit;
