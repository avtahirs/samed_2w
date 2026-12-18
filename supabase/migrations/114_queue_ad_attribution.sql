begin;

alter table public.system_job_registry
  drop constraint if exists system_job_registry_job_type_check;
alter table public.system_job_registry
  add constraint system_job_registry_job_type_check
  check(job_type in (
    'notification.create',
    'opportunity.match',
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
as $q$
declare
  v_id uuid;
begin
  if p_job_type not in (
    'notification.create','opportunity.match',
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
end $q$;

create or replace function public.enqueue_system_job(
  p_job_type text,
  p_payload jsonb,
  p_idempotency_key text,
  p_company uuid default null,
  p_max_attempts integer default 5
) returns uuid
language plpgsql security definer
set search_path=public
as $q$
declare
  v_key text;
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_job_type not in (
    'notification.create','opportunity.match',
    'ad.attribution.direct','ad.attribution.market_accept',
    'ad.attribution.market_transaction','ad.attribution.work_accept'
  ) then raise exception 'unsupported job type'; end if;

  if p_company is not null
     and not public.is_company_member(p_company)
     and not public.platform_has_permission('queue.manage')
  then raise exception 'company access required'; end if;

  v_key:=auth.uid()::text||':'||trim(p_idempotency_key);

  return public.enqueue_internal_system_job(
    p_job_type,p_payload,v_key,auth.uid(),p_company,p_max_attempts
  );
end $q$;

create or replace function public.record_attributed_ad_conversion_for_user(
  p_user uuid,
  p_event_type text,
  p_subject_type text,
  p_subject_id uuid,
  p_reference_id text
) returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  campaign_value uuid;
  days_value integer;
  dedupe_value text;
  inserted_id uuid;
begin
  if p_user is null or p_subject_id is null then return false; end if;
  if p_event_type not in ('connect','offer','accept','application','transaction') then return false; end if;
  if p_subject_type not in ('market_post','job_posting','content_post','company','professional_profile') then return false; end if;

  select attribution_days into days_value from public.advertising_settings where id=1;

  select c.id into campaign_value
  from public.ad_events e
  join public.ad_campaigns c on c.id=e.campaign_id
  where e.viewer_user_id=p_user
    and c.subject_type=p_subject_type
    and c.subject_id=p_subject_id
    and e.event_type in ('qualified_click','profile_view','save')
    and e.created_at>=clock_timestamp()-make_interval(days=>coalesce(days_value,30))
  order by e.created_at desc
  limit 1;

  if campaign_value is null then return false; end if;

  dedupe_value:=md5(
    campaign_value::text||':'||p_user::text||':'||p_event_type||':'||
    coalesce(p_reference_id,p_subject_id::text)
  );

  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,dedupe_key,metadata
  ) values(
    campaign_value,p_user,p_event_type,
    case when p_event_type='transaction' then 'transaction' else 'direct' end,
    0,dedupe_value,jsonb_build_object(
      'attributed_subject_type',p_subject_type,
      'attributed_subject_id',p_subject_id,
      'reference_id',p_reference_id,
      'delivery','queue'
    )
  )
  on conflict(dedupe_key) do nothing
  returning id into inserted_id;

  return inserted_id is not null;
end $$;

create or replace function public.record_market_response_ad_accept_internal(p_response uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
begin
  select * into r from public.market_responses where id=p_response;
  if r.id is null or r.status<>'accepted' then return false; end if;

  return public.record_attributed_ad_conversion_for_user(
    r.created_by,'accept','market_post',r.post_id,r.id::text
  );
end $$;

create or replace function public.record_market_transaction_ad_conversion_internal(p_post uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
begin
  if not exists(select 1 from public.market_posts p where p.id=p_post and p.status='completed')
  then return false; end if;

  select * into r
  from public.market_responses
  where post_id=p_post and status='accepted'
  order by updated_at desc
  limit 1;

  if r.id is null then return false; end if;

  return public.record_attributed_ad_conversion_for_user(
    r.created_by,'transaction','market_post',p_post,p_post::text
  );
end $$;

create or replace function public.record_job_application_ad_accept_internal(p_application uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  a public.job_applications;
begin
  select * into a from public.job_applications where id=p_application;
  if a.id is null or a.status<>'accepted' then return false; end if;

  return public.record_attributed_ad_conversion_for_user(
    a.applicant_id,'accept','job_posting',a.job_id,a.id::text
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

        elsif j.job_type='ad.attribution.direct' then
          perform public.record_attributed_ad_conversion_for_user(
            j.actor_user_id,
            j.payload->>'event_type',
            j.payload->>'subject_type',
            (j.payload->>'subject_id')::uuid,
            nullif(j.payload->>'reference_id','')
          );

        elsif j.job_type='ad.attribution.market_accept' then
          perform public.record_market_response_ad_accept_internal(
            (j.payload->>'response_id')::uuid
          );

        elsif j.job_type='ad.attribution.market_transaction' then
          perform public.record_market_transaction_ad_conversion_internal(
            (j.payload->>'post_id')::uuid
          );

        elsif j.job_type='ad.attribution.work_accept' then
          perform public.record_job_application_ad_accept_internal(
            (j.payload->>'application_id')::uuid
          );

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
      begin perform pgmq.archive('weondu_system',q.msg_id); exception when others then null; end;
      if v_job_id is not null then
        update public.system_job_registry
        set queue_message_sent_at=null,updated_at=clock_timestamp()
        where id=v_job_id and status not in ('completed','cancelled','manual_review');
      end if;
    end;
  end loop;

  return query select v_processed,v_completed,v_retried,v_manual;
end $$;

revoke execute on function
  public.record_attributed_ad_conversion_for_user(uuid,text,text,uuid,text),
  public.record_market_response_ad_accept_internal(uuid),
  public.record_market_transaction_ad_conversion_internal(uuid),
  public.record_job_application_ad_accept_internal(uuid)
from public,anon,authenticated;

commit;
