begin;

alter table public.system_job_registry
  drop constraint if exists system_job_registry_job_type_check;
alter table public.system_job_registry
  add constraint system_job_registry_job_type_check
  check(job_type in ('notification.create','opportunity.match'));

create or replace function public.enqueue_internal_system_job(
  p_job_type text,
  p_payload jsonb,
  p_idempotency_key text,
  p_actor uuid default null,
  p_company uuid default null,
  p_max_attempts integer default 5
) returns uuid
language plpgsql security definer
set search_path=public,pgmq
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
    job_type,actor_user_id,company_id,idempotency_key,payload,max_attempts
  ) values(
    p_job_type,p_actor,p_company,trim(p_idempotency_key),p_payload,p_max_attempts
  )
  on conflict(idempotency_key) do update
    set updated_at=public.system_job_registry.updated_at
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

create or replace function public.enqueue_system_job(
  p_job_type text,
  p_payload jsonb,
  p_idempotency_key text,
  p_company uuid default null,
  p_max_attempts integer default 5
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_key text;
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_job_type not in ('notification.create','opportunity.match')
  then raise exception 'unsupported job type'; end if;

  if p_company is not null
     and not public.is_company_member(p_company)
     and not public.platform_has_permission('queue.manage')
  then raise exception 'company access required'; end if;

  v_key:=auth.uid()::text||':'||trim(p_idempotency_key);

  return public.enqueue_internal_system_job(
    p_job_type,p_payload,v_key,auth.uid(),p_company,p_max_attempts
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
      set status='processing',
          attempts=v_attempt,
          locked_at=clock_timestamp(),
          updated_at=clock_timestamp()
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
          perform public.match_market_post_to_saved_searches(
            (j.payload->>'post_id')::uuid
          );

        else
          raise exception 'unsupported job type: %',j.job_type;
        end if;

        update public.system_job_registry
        set status='completed',
            finished_at=clock_timestamp(),
            locked_at=null,
            last_error=null,
            updated_at=clock_timestamp()
        where id=j.id;

        perform pgmq.archive('weondu_system',q.msg_id);
        v_completed:=v_completed+1;

      exception when others then
        if v_attempt>=j.max_attempts then
          update public.system_job_registry
          set status='manual_review',
              locked_at=null,
              last_error=left(sqlerrm,2000),
              updated_at=clock_timestamp()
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

create or replace function public.trigger_market_saved_search_alerts()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if new.status='active'
     and (tg_op='INSERT' or old.status is distinct from new.status)
  then
    perform public.enqueue_internal_system_job(
      'opportunity.match',
      jsonb_build_object('post_id',new.id),
      'opportunity-match:'||new.id::text||':'||
        coalesce(to_char(new.updated_at,'YYYYMMDDHH24MISSUS'),to_char(clock_timestamp(),'YYYYMMDDHH24MISSUS')),
      new.created_by,
      new.company_id,
      5
    );
  end if;

  return new;
end $$;

revoke execute on function public.enqueue_internal_system_job(text,jsonb,text,uuid,uuid,integer)
from public,anon,authenticated;

commit;
