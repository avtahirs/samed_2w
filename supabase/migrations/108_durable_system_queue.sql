begin;

create extension if not exists pgmq;
create extension if not exists pg_cron;

do $$
begin
  if not exists(select 1 from pgmq.list_queues() where queue_name='weondu_system') then
    perform pgmq.create('weondu_system');
  end if;
  if not exists(select 1 from pgmq.list_queues() where queue_name='weondu_dead_letter') then
    perform pgmq.create('weondu_dead_letter');
  end if;
end $$;

create table if not exists public.system_job_registry(
  id uuid primary key default gen_random_uuid(),
  queue_name text not null default 'weondu_system' check(queue_name in ('weondu_system')),
  job_type text not null check(job_type in ('notification.create')),
  actor_user_id uuid references public.profiles(id) on delete set null,
  company_id uuid references public.companies(id) on delete set null,
  idempotency_key text not null unique,
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'queued'
    check(status in ('queued','processing','retry','completed','manual_review','cancelled')),
  attempts integer not null default 0 check(attempts>=0),
  max_attempts integer not null default 5 check(max_attempts between 1 and 10),
  available_at timestamptz not null default now(),
  locked_at timestamptz,
  finished_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists system_job_registry_status_available_idx
  on public.system_job_registry(status,available_at,created_at);
create index if not exists system_job_registry_actor_idx
  on public.system_job_registry(actor_user_id,created_at desc);
create index if not exists system_job_registry_company_idx
  on public.system_job_registry(company_id,created_at desc);

alter table public.notifications
  add column if not exists source_job_id uuid references public.system_job_registry(id) on delete set null;
create unique index if not exists notifications_source_job_unique
  on public.notifications(source_job_id)
  where source_job_id is not null;

alter table public.system_job_registry enable row level security;
revoke all on public.system_job_registry from anon,authenticated;
grant select on public.system_job_registry to authenticated;

drop policy if exists system_job_registry_read on public.system_job_registry;
create policy system_job_registry_read on public.system_job_registry
for select to authenticated using(
  actor_user_id=auth.uid()
  or public.platform_has_permission('queue.view')
);

create or replace function public.enqueue_system_job(
  p_job_type text,
  p_payload jsonb,
  p_idempotency_key text,
  p_company uuid default null,
  p_max_attempts integer default 5
) returns uuid
language plpgsql security definer
set search_path=public,pgmq
as $$
declare
  v_id uuid;
  v_key text;
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_job_type not in ('notification.create')
  then raise exception 'unsupported job type'; end if;

  if p_company is not null and not public.is_company_member(p_company)
     and not public.platform_has_permission('queue.manage')
  then raise exception 'company access required'; end if;

  if p_payload is null or jsonb_typeof(p_payload)<>'object'
  then raise exception 'invalid job payload'; end if;

  if char_length(trim(coalesce(p_idempotency_key,''))) not between 8 and 180
  then raise exception 'invalid idempotency key'; end if;

  if p_max_attempts not between 1 and 10
  then raise exception 'invalid max attempts'; end if;

  v_key:=auth.uid()::text||':'||trim(p_idempotency_key);

  insert into public.system_job_registry(
    job_type,actor_user_id,company_id,idempotency_key,payload,max_attempts
  ) values(
    p_job_type,auth.uid(),p_company,v_key,p_payload,p_max_attempts
  )
  on conflict(idempotency_key) do update set
    updated_at=public.system_job_registry.updated_at
  returning id into v_id;

  if not exists(
    select 1 from public.system_job_registry
    where id=v_id and status in ('processing','retry','completed','manual_review','cancelled')
  ) then
    perform pgmq.send(
      queue_name=>'weondu_system',
      msg=>jsonb_build_object('job_id',v_id)
    );
  end if;

  return v_id;
end $$;

create or replace function public.enqueue_notification_job(
  p_user uuid,
  p_type text,
  p_title text,
  p_body text,
  p_entity_type text default null,
  p_entity_id uuid default null,
  p_idempotency_key text default null
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_key text;
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if not exists(select 1 from public.profiles where id=p_user and is_active)
  then raise exception 'target user unavailable'; end if;

  if char_length(trim(coalesce(p_type,''))) not between 2 and 80
     or char_length(trim(coalesce(p_title,''))) not between 2 and 240
     or char_length(coalesce(p_body,''))>4000
     or char_length(coalesce(p_entity_type,''))>100
  then raise exception 'invalid notification job'; end if;

  v_key:=coalesce(
    nullif(trim(coalesce(p_idempotency_key,'')),''),
    'notification:'||p_user::text||':'||
      md5(concat_ws('|',p_type,p_title,coalesce(p_body,''),coalesce(p_entity_type,''),coalesce(p_entity_id::text,'')))
  );

  return public.enqueue_system_job(
    'notification.create',
    jsonb_build_object(
      'user_id',p_user,
      'type',trim(p_type),
      'title',trim(p_title),
      'body',nullif(trim(coalesce(p_body,'')),''),
      'entity_type',nullif(trim(coalesce(p_entity_type,'')),''),
      'entity_id',p_entity_id
    ),
    v_key,
    null,
    5
  );
end $$;

create or replace function public.process_system_queue(p_batch_size integer default 25)
returns table(processed integer,completed integer,retried integer,manual_review integer)
language plpgsql security definer
set search_path=public,pgmq
as $$
declare
  q record;
  j public.system_job_registry;
  v_job_id uuid;
  v_attempt integer;
  v_delay integer;
  v_processed integer:=0;
  v_completed integer:=0;
  v_retried integer:=0;
  v_manual integer:=0;
begin
  if p_batch_size not between 1 and 100 then p_batch_size:=25; end if;

  for q in
    select * from pgmq.read(
      queue_name=>'weondu_system',
      vt=>120,
      qty=>p_batch_size
    )
  loop
    v_processed:=v_processed+1;

    begin
      v_job_id:=(q.message->>'job_id')::uuid;
      select * into j
      from public.system_job_registry
      where id=v_job_id
      for update;

      if j.id is null then
        perform pgmq.archive('weondu_system',q.msg_id);
        continue;
      end if;

      if j.status in ('completed','cancelled','manual_review') then
        perform pgmq.archive('weondu_system',q.msg_id);
        continue;
      end if;

      if j.available_at>clock_timestamp() then
        perform pgmq.set_vt(
          'weondu_system',
          q.msg_id,
          greatest(1,ceil(extract(epoch from (j.available_at-clock_timestamp())))::integer)
        );
        continue;
      end if;

      v_attempt:=j.attempts+1;
      update public.system_job_registry
      set status='processing',attempts=v_attempt,locked_at=clock_timestamp(),updated_at=clock_timestamp()
      where id=j.id;

      begin
        if j.job_type='notification.create' then
          insert into public.notifications(
            user_id,type,title,body,entity_type,entity_id,source_job_id
          ) values(
            (j.payload->>'user_id')::uuid,
            j.payload->>'type',
            j.payload->>'title',
            nullif(j.payload->>'body',''),
            nullif(j.payload->>'entity_type',''),
            nullif(j.payload->>'entity_id','')::uuid,
            j.id
          )
          on conflict(source_job_id) where source_job_id is not null do nothing;
        else
          raise exception 'unsupported job type: %',j.job_type;
        end if;

        update public.system_job_registry
        set status='completed',finished_at=clock_timestamp(),locked_at=null,last_error=null,updated_at=clock_timestamp()
        where id=j.id;
        perform pgmq.archive('weondu_system',q.msg_id);
        v_completed:=v_completed+1;

      exception when others then
        if v_attempt>=j.max_attempts then
          update public.system_job_registry
          set status='manual_review',locked_at=null,last_error=left(sqlerrm,2000),updated_at=clock_timestamp()
          where id=j.id;

          perform pgmq.send(
            queue_name=>'weondu_dead_letter',
            msg=>jsonb_build_object(
              'job_id',j.id,
              'job_type',j.job_type,
              'attempts',v_attempt,
              'error',left(sqlerrm,1000),
              'failed_at',clock_timestamp()
            )
          );
          perform pgmq.archive('weondu_system',q.msg_id);
          v_manual:=v_manual+1;
        else
          v_delay:=case v_attempt
            when 1 then 60
            when 2 then 300
            when 3 then 1800
            else 7200
          end;

          update public.system_job_registry
          set status='retry',
              available_at=clock_timestamp()+make_interval(secs=>v_delay),
              locked_at=null,
              last_error=left(sqlerrm,2000),
              updated_at=clock_timestamp()
          where id=j.id;

          perform pgmq.set_vt('weondu_system',q.msg_id,v_delay);
          v_retried:=v_retried+1;
        end if;
      end;
    exception when others then
      begin
        perform pgmq.set_vt('weondu_system',q.msg_id,300);
      exception when others then
        null;
      end;
    end;
  end loop;

  return query select v_processed,v_completed,v_retried,v_manual;
end $$;

create or replace function public.admin_queue_snapshot()
returns table(
  queued bigint,
  processing bigint,
  retrying bigint,
  manual_review bigint,
  completed_24h bigint,
  cancelled_24h bigint,
  oldest_wait_seconds bigint,
  total_attempts_24h bigint
)
language plpgsql stable security definer
set search_path=public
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
    coalesce(sum(attempts) filter(where updated_at>=clock_timestamp()-interval '24 hours'),0)::bigint
  from public.system_job_registry;
end $$;

create or replace function public.admin_retry_system_job(p_job uuid)
returns void
language plpgsql security definer
set search_path=public,pgmq
as $$
declare j public.system_job_registry;
begin
  if not public.platform_has_permission('queue.manage')
  then raise exception 'not authorized'; end if;

  select * into j from public.system_job_registry where id=p_job for update;
  if j.id is null then raise exception 'job not found'; end if;
  if j.status not in ('manual_review','retry')
  then raise exception 'job is not retryable'; end if;

  update public.system_job_registry
  set status='queued',attempts=0,available_at=clock_timestamp(),locked_at=null,
      finished_at=null,last_error=null,updated_at=clock_timestamp()
  where id=j.id;

  perform pgmq.send('weondu_system',jsonb_build_object('job_id',j.id));

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'system_job_retried','system_job',j.id,jsonb_build_object('job_type',j.job_type));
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

  update public.system_job_registry
  set status='cancelled',locked_at=null,finished_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=j.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'system_job_cancelled','system_job',j.id,jsonb_build_object('job_type',j.job_type));
end $$;

-- Queue permissions are operational and may be delegated without exposing owner-only finance/system secrets.
create or replace function public.owner_set_platform_admin_access(
  p_user uuid,p_permissions text[],p_active boolean,p_expires_at timestamptz,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'trade.view','trade.manage',
    'advertising.view','advertising.manage',
    'queue.view','queue.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active)
  then raise exception 'active user required'; end if;
  if p_active and cardinality(coalesce(p_permissions,'{}'::text[]))<1
  then raise exception 'at least one permission required'; end if;
  if exists(select 1 from unnest(coalesce(p_permissions,'{}'::text[])) x where not (x=any(allowed)))
  then raise exception 'invalid platform permission'; end if;
  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active
  then raise exception 'active access expiry must be in the future'; end if;
  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;

  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(
    p_user,
    array(select distinct x from unnest(coalesce(p_permissions,'{}'::text[])) x order by x),
    p_active,p_expires_at,nullif(trim(coalesce(p_note,'')),''),
    auth.uid(),clock_timestamp()
  )
  on conflict(user_id) do update set
    permissions=excluded.permissions,active=excluded.active,expires_at=excluded.expires_at,
    note=excluded.note,assigned_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),
    'new_permissions',to_jsonb(coalesce(p_permissions,'{}'::text[])),
    'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at
  ));
end $$;

revoke execute on function
  public.enqueue_system_job(text,jsonb,text,uuid,integer),
  public.enqueue_notification_job(uuid,text,text,text,text,uuid,text),
  public.process_system_queue(integer),
  public.admin_queue_snapshot(),
  public.admin_retry_system_job(uuid),
  public.admin_cancel_system_job(uuid)
from public,anon,authenticated;

grant execute on function
  public.enqueue_system_job(text,jsonb,text,uuid,integer),
  public.enqueue_notification_job(uuid,text,text,text,text,uuid,text)
to authenticated;

grant execute on function
  public.admin_queue_snapshot(),
  public.admin_retry_system_job(uuid),
  public.admin_cancel_system_job(uuid)
to authenticated;

do $$
declare
  existing_job bigint;
begin
  select jobid into existing_job from cron.job where jobname='weondu-system-queue-worker' limit 1;
  if existing_job is not null then
    perform cron.unschedule(existing_job);
  end if;
  perform cron.schedule(
    'weondu-system-queue-worker',
    '10 seconds',
    'select public.process_system_queue(25);'
  );
end $$;

commit;
