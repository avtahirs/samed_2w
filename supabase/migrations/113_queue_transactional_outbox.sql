begin;

alter table public.system_job_registry
  add column if not exists queue_message_sent_at timestamptz;

create index if not exists system_job_registry_outbox_idx
  on public.system_job_registry(status,available_at,queue_message_sent_at,created_at);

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
  if p_job_type not in ('notification.create','opportunity.match')
  then raise exception 'unsupported job type'; end if;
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

create or replace function public.dispatch_system_outbox(p_batch_size integer default 100)
returns integer
language plpgsql security definer
set search_path=public,pgmq
as $$
declare
  j record;
  sent_count integer:=0;
begin
  if p_batch_size not between 1 and 500 then p_batch_size:=100; end if;

  for j in
    select id
    from public.system_job_registry
    where status in ('queued','retry')
      and available_at<=clock_timestamp()
      and queue_message_sent_at is null
    order by created_at
    for update skip locked
    limit p_batch_size
  loop
    perform pgmq.send(
      queue_name=>'weondu_system',
      msg=>jsonb_build_object('job_id',j.id)
    );

    update public.system_job_registry
    set queue_message_sent_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=j.id;

    sent_count:=sent_count+1;
  end loop;

  return sent_count;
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
  values(auth.uid(),'system_job_retried','system_job',j.id,jsonb_build_object('job_type',j.job_type));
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
    select * from pgmq.read(queue_name=>'weondu_system',vt=>120,qty=>p_batch_size)
  loop
    v_processed:=v_processed+1;

    begin
      v_job_id:=(q.message->>'job_id')::uuid;
      select * into j from public.system_job_registry where id=v_job_id for update;

      if j.id is null then
        perform pgmq.archive('weondu_system',q.msg_id);
        continue;
      end if;

      if j.status in ('completed','cancelled','manual_review') then
        perform pgmq.archive('weondu_system',q.msg_id);
        continue;
      end if;

      if j.available_at>clock_timestamp() then
        perform pgmq.archive('weondu_system',q.msg_id);
        update public.system_job_registry
        set queue_message_sent_at=null,updated_at=clock_timestamp()
        where id=j.id;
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

        elsif j.job_type='opportunity.match' then
          perform public.match_market_post_to_saved_searches((j.payload->>'post_id')::uuid);

        else
          raise exception 'unsupported job type: %',j.job_type;
        end if;

        update public.system_job_registry
        set status='completed',finished_at=clock_timestamp(),locked_at=null,last_error=null,
            updated_at=clock_timestamp()
        where id=j.id;

        perform pgmq.archive('weondu_system',q.msg_id);
        v_completed:=v_completed+1;

      exception when others then
        perform pgmq.archive('weondu_system',q.msg_id);

        if v_attempt>=j.max_attempts then
          update public.system_job_registry
          set status='manual_review',queue_message_sent_at=null,locked_at=null,
              last_error=left(sqlerrm,2000),updated_at=clock_timestamp()
          where id=j.id;

          perform pgmq.send(
            queue_name=>'weondu_dead_letter',
            msg=>jsonb_build_object(
              'job_id',j.id,'job_type',j.job_type,'attempts',v_attempt,
              'error',left(sqlerrm,1000),'failed_at',clock_timestamp()
            )
          );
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
              queue_message_sent_at=null,
              locked_at=null,
              last_error=left(sqlerrm,2000),
              updated_at=clock_timestamp()
          where id=j.id;
          v_retried:=v_retried+1;
        end if;
      end;
    exception when others then
      begin
        perform pgmq.archive('weondu_system',q.msg_id);
      exception when others then null;
      end;
      if v_job_id is not null then
        update public.system_job_registry
        set queue_message_sent_at=null,updated_at=clock_timestamp()
        where id=v_job_id and status not in ('completed','cancelled','manual_review');
      end if;
    end;
  end loop;

  return query select v_processed,v_completed,v_retried,v_manual;
end $$;

do $$
declare
  existing_job bigint;
begin
  select jobid into existing_job from cron.job where jobname='weondu-system-queue-worker' limit 1;
  if existing_job is not null then perform cron.unschedule(existing_job); end if;

  perform cron.schedule(
    'weondu-system-queue-worker',
    '10 seconds',
    'select public.dispatch_system_outbox(100); select public.process_system_queue(50);'
  );
end $$;

revoke execute on function public.dispatch_system_outbox(integer)
from public,anon,authenticated;

commit;
