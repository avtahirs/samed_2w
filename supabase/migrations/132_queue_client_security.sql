begin;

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
  actor_id uuid:=auth.uid();
  ref_id uuid;
  subject_id uuid;
  event_type text;
  subject_type text;
  v_key text;
begin
  if actor_id is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_company is not null
  then raise exception 'company scope is not accepted for client queue requests'; end if;

  if p_job_type not in (
    'ad.attribution.direct',
    'ad.attribution.market_accept',
    'ad.attribution.market_transaction',
    'ad.attribution.work_accept'
  ) then raise exception 'unsupported client queue job'; end if;

  if p_payload is null or jsonb_typeof(p_payload)<>'object'
  then raise exception 'invalid job payload'; end if;

  if p_max_attempts not between 1 and 5
  then raise exception 'invalid max attempts'; end if;

  if p_job_type='ad.attribution.direct' then
    event_type:=p_payload->>'event_type';
    subject_type:=p_payload->>'subject_type';
    subject_id:=(p_payload->>'subject_id')::uuid;
    ref_id:=nullif(p_payload->>'reference_id','')::uuid;

    if event_type='offer' and subject_type='market_post' then
      if not exists(
        select 1 from public.market_responses r
        where r.id=ref_id and r.post_id=subject_id and r.created_by=actor_id
      ) then raise exception 'invalid offer attribution'; end if;

    elsif event_type='connect' and subject_type='market_post' then
      if not exists(
        select 1
        from public.connect_sessions cs
        join public.market_responses r on r.id=cs.market_response_id
        where cs.id=ref_id
          and cs.requested_by=actor_id
          and r.post_id=subject_id
      ) then raise exception 'invalid connect attribution'; end if;

    elsif event_type='application' and subject_type='job_posting' then
      if not exists(
        select 1 from public.job_applications a
        where a.id=ref_id and a.job_id=subject_id and a.applicant_id=actor_id
      ) then raise exception 'invalid application attribution'; end if;

    else
      raise exception 'invalid direct attribution type';
    end if;

  elsif p_job_type='ad.attribution.market_accept' then
    ref_id:=(p_payload->>'response_id')::uuid;
    if not exists(
      select 1
      from public.market_responses r
      join public.market_posts p on p.id=r.post_id
      where r.id=ref_id
        and r.status='accepted'
        and public.is_company_member(p.company_id)
    ) then raise exception 'invalid market acceptance attribution'; end if;

  elsif p_job_type='ad.attribution.market_transaction' then
    subject_id:=(p_payload->>'post_id')::uuid;
    if not exists(
      select 1 from public.market_posts p
      where p.id=subject_id
        and p.status='completed'
        and (public.is_company_member(p.company_id) or public.is_admin())
    ) then raise exception 'invalid market transaction attribution'; end if;

  elsif p_job_type='ad.attribution.work_accept' then
    ref_id:=(p_payload->>'application_id')::uuid;
    if not exists(
      select 1
      from public.job_applications a
      join public.job_postings j on j.id=a.job_id
      where a.id=ref_id
        and a.status='accepted'
        and (
          public.is_admin()
          or (
            public.is_company_member(j.company_id)
            and public.current_company_has_permission('work.application_decide')
          )
        )
    ) then raise exception 'invalid work acceptance attribution'; end if;
  end if;

  if char_length(trim(coalesce(p_idempotency_key,''))) not between 8 and 180
  then raise exception 'invalid idempotency key'; end if;

  v_key:=actor_id::text||':'||trim(p_idempotency_key);

  return public.enqueue_internal_system_job(
    p_job_type,
    p_payload,
    v_key,
    actor_id,
    null,
    p_max_attempts
  );
end $$;

revoke execute on function public.enqueue_notification_job(uuid,text,text,text,text,uuid,text)
from authenticated;

revoke execute on function public.enqueue_system_job(text,jsonb,text,uuid,integer)
from public,anon,authenticated;
grant execute on function public.enqueue_system_job(text,jsonb,text,uuid,integer)
to authenticated;

commit;
