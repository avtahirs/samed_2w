begin;

alter table public.system_job_registry
  add column if not exists priority smallint not null default 50
  check(priority between 1 and 100);

update public.system_job_registry
set priority=case
  when job_type='system.heartbeat' then 100
  when job_type='notification.create' then 80
  when job_type like 'ad.attribution.%' then 60
  when job_type='opportunity.match' then 50
  when job_type='opportunity.digest' then 30
  else 50
end;

create index if not exists system_job_registry_dispatch_priority_idx
  on public.system_job_registry(status,available_at,queue_message_sent_at,priority desc,created_at);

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
  v_priority smallint;
begin
  if p_job_type not in (
    'notification.create','opportunity.match','opportunity.digest','system.heartbeat',
    'ad.attribution.direct','ad.attribution.market_accept',
    'ad.attribution.market_transaction','ad.attribution.work_accept'
  ) then raise exception 'unsupported job type'; end if;

  if p_payload is null or jsonb_typeof(p_payload)<>'object'
  then raise exception 'invalid job payload'; end if;

  if char_length(trim(coalesce(p_idempotency_key,''))) not between 8 and 180
  then raise exception 'invalid idempotency key'; end if;

  if p_max_attempts not between 1 and 10
  then raise exception 'invalid max attempts'; end if;

  v_priority:=case
    when p_job_type='system.heartbeat' then 100
    when p_job_type='notification.create' then 80
    when p_job_type like 'ad.attribution.%' then 60
    when p_job_type='opportunity.match' then 50
    when p_job_type='opportunity.digest' then 30
    else 50
  end;

  insert into public.system_job_registry(
    job_type,actor_user_id,company_id,idempotency_key,payload,max_attempts,
    queue_message_sent_at,priority
  ) values(
    p_job_type,p_actor,p_company,trim(p_idempotency_key),p_payload,p_max_attempts,
    null,v_priority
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
    order by priority desc,available_at,created_at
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

commit;
