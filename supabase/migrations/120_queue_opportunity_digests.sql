begin;

alter table public.system_job_registry
  drop constraint if exists system_job_registry_job_type_check;
alter table public.system_job_registry
  add constraint system_job_registry_job_type_check
  check(job_type in (
    'notification.create',
    'opportunity.match',
    'opportunity.digest',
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
as $$
declare
  v_id uuid;
begin
  if p_job_type not in (
    'notification.create','opportunity.match','opportunity.digest',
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
end $$;

create or replace function public.process_opportunity_alert_digest(p_frequency text)
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  s public.saved_searches;
  pending_count integer;
  top_match public.opportunity_alert_matches;
  delivered integer:=0;
  due boolean;
  member_row record;
begin
  if p_frequency not in ('daily','weekly')
  then raise exception 'invalid frequency'; end if;

  for s in
    select * from public.saved_searches
    where is_active and alert_frequency=p_frequency
  loop
    due:=case
      when p_frequency='daily'
        then s.last_digest_at is null or s.last_digest_at<=clock_timestamp()-interval '23 hours'
      else s.last_digest_at is null or s.last_digest_at<=clock_timestamp()-interval '6 days 23 hours'
    end;

    if not due then continue; end if;

    select count(*)::integer into pending_count
    from public.opportunity_alert_matches m
    where m.saved_search_id=s.id and m.digest_delivered_at is null;

    if pending_count>0 then
      select * into top_match
      from public.opportunity_alert_matches m
      where m.saved_search_id=s.id and m.digest_delivered_at is null
      order by m.match_score desc,m.created_at desc
      limit 1;

      for member_row in
        select cm.user_id
        from public.company_members cm
        where cm.company_id=s.company_id
          and exists(
            select 1 from public.notification_preferences np
            where np.user_id=cm.user_id and np.in_app
          )
      loop
        perform public.enqueue_internal_system_job(
          'notification.create',
          jsonb_build_object(
            'user_id',member_row.user_id,
            'type','opportunity_alert_digest',
            'title',pending_count||' yeni fırsat eşleşmesi',
            'body','"'||s.name||'" kayıtlı aramanız için '||pending_count||
              ' yeni eşleşme var. En güçlü eşleşme: %'||top_match.match_score||'.',
            'entity_type','market_post',
            'entity_id',top_match.post_id
          ),
          'opportunity-digest-notification:'||p_frequency||':'||s.id::text||':'||
            to_char(clock_timestamp(),'YYYYMMDD')||':'||member_row.user_id::text,
          s.created_by,s.company_id,5
        );
      end loop;

      update public.opportunity_alert_matches
      set digest_delivered_at=clock_timestamp()
      where saved_search_id=s.id and digest_delivered_at is null;

      delivered:=delivered+1;
    end if;

    update public.saved_searches
    set last_digest_at=clock_timestamp()
    where id=s.id;
  end loop;

  return delivered;
end $$;

create or replace function public.enqueue_opportunity_alert_digest(p_frequency text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  key_value text;
begin
  if p_frequency not in ('daily','weekly')
  then raise exception 'invalid frequency'; end if;

  key_value:='opportunity-digest:'||p_frequency||':'||
    case
      when p_frequency='daily' then to_char(clock_timestamp(),'YYYYMMDD')
      else to_char(date_trunc('week',clock_timestamp()),'IYYYIW')
    end;

  return public.enqueue_internal_system_job(
    'opportunity.digest',
    jsonb_build_object('frequency',p_frequency),
    key_value,
    null,null,5
  );
end $$;

commit;
