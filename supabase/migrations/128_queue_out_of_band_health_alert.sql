begin;

create or replace function public.queue_health_alert()
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  manual_count integer;
  stale_count integer;
  waiting_count integer;
  oldest_seconds integer;
  heartbeat_age integer;
  owner_row record;
  notified_count integer:=0;
  body_value text;
begin
  select
    count(*) filter(where status='manual_review'),
    count(*) filter(where status='processing' and locked_at<clock_timestamp()-interval '5 minutes'),
    count(*) filter(where status in ('queued','retry')),
    coalesce(max(extract(epoch from (clock_timestamp()-created_at))) filter(where status in ('queued','retry')),0)::integer
  into manual_count,stale_count,waiting_count,oldest_seconds
  from public.system_job_registry;

  select coalesce(
    extract(epoch from (clock_timestamp()-last_completed_at))::integer,
    999999
  )
  into heartbeat_age
  from public.system_queue_heartbeat
  where id=1;

  if manual_count=0
     and stale_count=0
     and oldest_seconds<300
     and heartbeat_age<180
  then return 0; end if;

  body_value:='Manuel inceleme: '||manual_count||
    ' · Takılı işlem: '||stale_count||
    ' · Bekleyen/retry: '||waiting_count||
    ' · En eski bekleme: '||oldest_seconds||
    ' sn · Worker heartbeat: '||heartbeat_age||' sn';

  for owner_row in
    select po.user_id
    from public.platform_owners po
    join public.profiles p on p.id=po.user_id and p.is_active
    where po.active
  loop
    if not exists(
      select 1 from public.notifications n
      where n.user_id=owner_row.user_id
        and n.type='system_queue_alert'
        and n.created_at>=clock_timestamp()-interval '15 minutes'
    ) then
      insert into public.notifications(
        user_id,type,title,body,entity_type,entity_id
      ) values(
        owner_row.user_id,
        'system_queue_alert',
        'WEONDU sistem kuyruğu dikkat gerektiriyor',
        body_value,
        'system_queue',
        null
      );
      notified_count:=notified_count+1;
    end if;
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select null,'system_queue_health_alert','system_queue',null,
    jsonb_build_object(
      'manual_review',manual_count,
      'stale_processing',stale_count,
      'waiting',waiting_count,
      'oldest_wait_seconds',oldest_seconds,
      'heartbeat_age_seconds',heartbeat_age,
      'owner_notifications',notified_count
    )
  where notified_count>0;

  return notified_count;
end $$;

commit;
