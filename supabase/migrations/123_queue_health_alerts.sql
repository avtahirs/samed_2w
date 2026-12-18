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
  owner_row record;
  queued_count integer:=0;
  bucket text;
begin
  select
    count(*) filter(where status='manual_review'),
    count(*) filter(where status='processing' and locked_at<clock_timestamp()-interval '5 minutes'),
    count(*) filter(where status in ('queued','retry')),
    coalesce(max(extract(epoch from (clock_timestamp()-created_at))) filter(where status in ('queued','retry')),0)::integer
  into manual_count,stale_count,waiting_count,oldest_seconds
  from public.system_job_registry;

  if manual_count=0 and stale_count=0 and oldest_seconds<300 then
    return 0;
  end if;

  bucket:=to_char(date_trunc('hour',clock_timestamp())+
    make_interval(mins=15*floor(extract(minute from clock_timestamp())/15)::integer),
    'YYYYMMDDHH24MI');

  for owner_row in
    select po.user_id
    from public.platform_owners po
    join public.profiles p on p.id=po.user_id and p.is_active
    where po.active
  loop
    perform public.enqueue_internal_system_job(
      'notification.create',
      jsonb_build_object(
        'user_id',owner_row.user_id,
        'type','system_queue_alert',
        'title','WEONDU sistem kuyruğu dikkat gerektiriyor',
        'body','Manuel inceleme: '||manual_count||
          ' · Takılı işlem: '||stale_count||
          ' · Bekleyen/retry: '||waiting_count||
          ' · En eski bekleme: '||oldest_seconds||' sn',
        'entity_type','system_queue'
      ),
      'queue-health-alert:'||bucket||':'||owner_row.user_id::text,
      null,null,5
    );
    queued_count:=queued_count+1;
  end loop;

  return queued_count;
end $$;

do $$
declare j bigint;
begin
  select jobid into j from cron.job where jobname='weondu-system-queue-health-alert' limit 1;
  if j is not null then perform cron.unschedule(j); end if;

  perform cron.schedule(
    'weondu-system-queue-health-alert',
    '*/5 * * * *',
    'select public.queue_health_alert();'
  );
end
$$;

revoke execute on function public.queue_health_alert()
from public,anon,authenticated;

commit;
