begin;

create table if not exists public.critical_operation_receipts(
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null references public.profiles(id) on delete cascade,
  company_id uuid references public.companies(id) on delete set null,
  operation_type text not null check(operation_type in (
    'market.submit_response',
    'market.accept_response',
    'market.complete',
    'connect.create',
    'connect.respond',
    'work.apply',
    'work.application_status'
  )),
  operation_key text not null,
  payload_hash text not null,
  status text not null default 'processing' check(status in ('processing','completed')),
  result jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  unique(actor_user_id,operation_type,operation_key)
);

create index if not exists critical_operation_receipts_actor_idx
  on public.critical_operation_receipts(actor_user_id,created_at desc);
create index if not exists critical_operation_receipts_company_idx
  on public.critical_operation_receipts(company_id,created_at desc);

alter table public.critical_operation_receipts enable row level security;
revoke all on public.critical_operation_receipts from anon,authenticated;
grant select on public.critical_operation_receipts to authenticated;

drop policy if exists critical_operation_receipts_read on public.critical_operation_receipts;
create policy critical_operation_receipts_read on public.critical_operation_receipts
for select to authenticated using(
  actor_user_id=auth.uid()
  or public.platform_has_permission('queue.view')
);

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
  post_id uuid;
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
  from public.critical_operation_receipts
  where actor_user_id=actor_id
    and operation_type=p_operation_type
    and operation_key=trim(p_operation_key)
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
    post_id:=(p_payload->>'post_id')::uuid;
    response_kind:=p_payload->>'response_kind';
    amount_value:=case when nullif(p_payload->>'amount','') is null then null else (p_payload->>'amount')::numeric end;
    lead_value:=case when nullif(p_payload->>'lead_time_days','') is null then null else (p_payload->>'lead_time_days')::integer end;

    response_id:=public.submit_market_response(
      post_id,
      response_kind,
      amount_value,
      p_payload->>'currency',
      lead_value,
      coalesce(p_payload->>'note','')
    );
    result_value:=jsonb_build_object('response_id',response_id,'post_id',post_id);

  elsif p_operation_type='market.accept_response' then
    response_id:=(p_payload->>'response_id')::uuid;
    perform public.accept_market_response(response_id);
    select post_id into post_id from public.market_responses where id=response_id;
    result_value:=jsonb_build_object('response_id',response_id,'post_id',post_id,'accepted',true);

  elsif p_operation_type='market.complete' then
    post_id:=(p_payload->>'post_id')::uuid;
    perform public.complete_market_post(post_id);
    result_value:=jsonb_build_object('post_id',post_id,'completed',true);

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
      market_response_value,
      operation_value,
      requested_start_value,
      duration_value,
      coalesce(p_payload->>'agenda','')
    );
    result_value:=jsonb_build_object(
      'session_id',session_id,
      'market_response_id',market_response_value,
      'operation_id',operation_value
    );

  elsif p_operation_type='connect.respond' then
    session_id:=(p_payload->>'session_id')::uuid;
    scheduled_start_value:=case
      when nullif(p_payload->>'scheduled_start','') is null then null
      else (p_payload->>'scheduled_start')::timestamptz end;
    duration_value:=coalesce(nullif(p_payload->>'duration_minutes','')::integer,30);

    perform public.respond_connect_session(
      session_id,
      p_payload->>'decision',
      scheduled_start_value,
      duration_value,
      coalesce(p_payload->>'meeting_url',''),
      coalesce(p_payload->>'response_note','')
    );
    result_value:=jsonb_build_object(
      'session_id',session_id,
      'decision',p_payload->>'decision'
    );

  elsif p_operation_type='work.apply' then
    post_id:=(p_payload->>'job_id')::uuid;
    application_id:=public.submit_job_application(
      post_id,
      nullif(p_payload->>'cover_note','')
    );
    result_value:=jsonb_build_object('application_id',application_id,'job_id',post_id);

  elsif p_operation_type='work.application_status' then
    application_id:=(p_payload->>'application_id')::uuid;
    perform public.set_job_application_status(application_id,p_payload->>'status');
    select job_id into post_id from public.job_applications where id=application_id;
    result_value:=jsonb_build_object(
      'application_id',application_id,
      'job_id',post_id,
      'status',p_payload->>'status'
    );
  end if;

  update public.critical_operation_receipts
  set status='completed',result=result_value,completed_at=clock_timestamp()
  where id=existing.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    actor_id,
    'critical_operation_completed',
    'critical_operation',
    existing.id,
    jsonb_build_object(
      'operation_type',p_operation_type,
      'operation_key',trim(p_operation_key),
      'company_id',company_value
    )
  );

  return result_value;
end $$;

revoke execute on function public.execute_critical_operation(text,text,jsonb)
from public,anon,authenticated;
grant execute on function public.execute_critical_operation(text,text,jsonb)
to authenticated;

commit;
