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

  return jsonb_build_object(
    'ok',worker_ok and coalesce(dlq,0)=0,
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
    'database',true,
    'queue_worker',false,
    'queue_backlog',null,
    'manual_attention',true,
    'checked_at',clock_timestamp()
  );
end $$;

revoke execute on function public.public_system_health()
from public,anon,authenticated;
grant execute on function public.public_system_health()
to anon,authenticated;

commit;
