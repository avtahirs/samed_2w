begin;

create or replace function public.execute_critical_operation(
  p_operation_type text,
  p_operation_key text,
  p_payload jsonb
) returns jsonb
language plpgsql security definer
set search_path=public
as $$
declare
  actor_id uuid:=auth.uid();
  company_value uuid;
  payload_hash_value text;
  existing public.critical_operation_receipts;
  result_value jsonb:='{}'::jsonb;
  response_id uuid;
  session_id uuid;
  application_id uuid;
  subject_id uuid;
  response_kind text;
  amount_value numeric;
  lead_value integer;
  market_response_value uuid;
  operation_value uuid;
  requested_start_value timestamptz;
  scheduled_start_value timestamptz;
  duration_value integer;
begin
  if actor_id is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_operation_type not in (
    'market.submit_response','market.accept_response','market.complete',
    'connect.create','connect.respond','work.apply','work.application_status'
  ) then raise exception 'unsupported critical operation'; end if;

  if char_length(trim(coalesce(p_operation_key,''))) not between 16 and 120
  then raise exception 'invalid operation key'; end if;

  if p_payload is null or jsonb_typeof(p_payload)<>'object'
  then raise exception 'invalid operation payload'; end if;

  perform pg_advisory_xact_lock(
    hashtextextended(actor_id::text||':'||p_operation_type||':'||trim(p_operation_key),0)
  );

  payload_hash_value:=encode(digest(p_payload::text,'sha256'),'hex');
  company_value:=public.current_company_id();

  select * into existing
  from public.critical_operation_receipts r
  where r.actor_user_id=actor_id
    and r.operation_type=p_operation_type
    and r.operation_key=trim(p_operation_key)
  for update;

  if existing.id is not null then
    if existing.payload_hash<>payload_hash_value
    then raise exception 'operation key reused with different payload'; end if;

    if existing.status='completed' then
      return existing.result;
    end if;
  else
    insert into public.critical_operation_receipts(
      actor_user_id,company_id,operation_type,operation_key,payload_hash,status
    ) values(
      actor_id,company_value,p_operation_type,trim(p_operation_key),payload_hash_value,'processing'
    )
    returning * into existing;
  end if;

  if p_operation_type='market.submit_response' then
    subject_id:=(p_payload->>'post_id')::uuid;
    response_kind:=p_payload->>'response_kind';
    amount_value:=case when nullif(p_payload->>'amount','') is null then null else (p_payload->>'amount')::numeric end;
    lead_value:=case when nullif(p_payload->>'lead_time_days','') is null then null else (p_payload->>'lead_time_days')::integer end;

    response_id:=public.submit_market_response(
      subject_id,response_kind,amount_value,p_payload->>'currency',lead_value,coalesce(p_payload->>'note','')
    );
    result_value:=jsonb_build_object('response_id',response_id,'post_id',subject_id);

  elsif p_operation_type='market.accept_response' then
    response_id:=(p_payload->>'response_id')::uuid;
    perform public.accept_market_response(response_id);
    select mr.post_id into subject_id from public.market_responses mr where mr.id=response_id;
    result_value:=jsonb_build_object('response_id',response_id,'post_id',subject_id,'accepted',true);

  elsif p_operation_type='market.complete' then
    subject_id:=(p_payload->>'post_id')::uuid;
    perform public.complete_market_post(subject_id);
    result_value:=jsonb_build_object('post_id',subject_id,'completed',true);

  elsif p_operation_type='connect.create' then
    market_response_value:=case
      when nullif(p_payload->>'market_response_id','') is null then null
      else (p_payload->>'market_response_id')::uuid end;
    operation_value:=case
      when nullif(p_payload->>'operation_id','') is null then null
      else (p_payload->>'operation_id')::uuid end;
    requested_start_value:=(p_payload->>'requested_start')::timestamptz;
    duration_value:=(p_payload->>'duration_minutes')::integer;

    session_id:=public.create_connect_session(
      market_response_value,operation_value,requested_start_value,duration_value,coalesce(p_payload->>'agenda','')
    );
    result_value:=jsonb_build_object(
      'session_id',session_id,'market_response_id',market_response_value,'operation_id',operation_value
    );

  elsif p_operation_type='connect.respond' then
    session_id:=(p_payload->>'session_id')::uuid;
    scheduled_start_value:=case
      when nullif(p_payload->>'scheduled_start','') is null then null
      else (p_payload->>'scheduled_start')::timestamptz end;
    duration_value:=coalesce((nullif(p_payload->>'duration_minutes',''))::integer,30);

    perform public.respond_connect_session(
      session_id,p_payload->>'decision',scheduled_start_value,duration_value,
      coalesce(p_payload->>'meeting_url',''),coalesce(p_payload->>'response_note','')
    );
    result_value:=jsonb_build_object('session_id',session_id,'decision',p_payload->>'decision');

  elsif p_operation_type='work.apply' then
    subject_id:=(p_payload->>'job_id')::uuid;
    application_id:=public.submit_job_application(subject_id,nullif(p_payload->>'cover_note',''));
    result_value:=jsonb_build_object('application_id',application_id,'job_id',subject_id);

  elsif p_operation_type='work.application_status' then
    application_id:=(p_payload->>'application_id')::uuid;
    perform public.set_job_application_status(application_id,p_payload->>'status');
    select ja.job_id into subject_id from public.job_applications ja where ja.id=application_id;
    result_value:=jsonb_build_object(
      'application_id',application_id,'job_id',subject_id,'status',p_payload->>'status'
    );
  end if;

  update public.critical_operation_receipts r
  set status='completed',result=result_value,completed_at=clock_timestamp()
  where r.id=existing.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    actor_id,'critical_operation_completed','critical_operation',existing.id,
    jsonb_build_object(
      'operation_type',p_operation_type,'operation_key',trim(p_operation_key),'company_id',company_value
    )
  );

  return result_value;
end $$;

commit;
