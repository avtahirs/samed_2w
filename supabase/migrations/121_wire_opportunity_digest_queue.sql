begin;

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

        elsif j.job_type='opportunity.digest' then
          perform public.process_opportunity_alert_digest(j.payload->>'frequency');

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


do $do$
declare j bigint;
begin
  select jobid into j from cron.job where jobname='weondu-opportunity-alert-daily' limit 1;
  if j is not null then perform cron.unschedule(j); end if;
  perform cron.schedule('weondu-opportunity-alert-daily','15 6 * * *','select public.enqueue_opportunity_alert_digest(''daily'');');

  j:=null;
  select jobid into j from cron.job where jobname='weondu-opportunity-alert-weekly' limit 1;
  if j is not null then perform cron.unschedule(j); end if;
  perform cron.schedule('weondu-opportunity-alert-weekly','30 6 * * 1','select public.enqueue_opportunity_alert_digest(''weekly'');');
end
$do$;

commit;
