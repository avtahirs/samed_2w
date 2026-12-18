begin;

create or replace function public.record_market_response_ad_accept(p_response uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
  campaign_value uuid;
  days_value integer;
  dedupe_value text;
  inserted_id uuid;
begin
  select * into r from public.market_responses where id=p_response;
  if r.id is null or r.status<>'accepted' then return false; end if;
  if not exists(
    select 1 from public.market_posts p
    where p.id=r.post_id and public.is_company_member(p.company_id)
  ) then return false; end if;

  select attribution_days into days_value from public.advertising_settings where id=1;
  select c.id into campaign_value
  from public.ad_events e
  join public.ad_campaigns c on c.id=e.campaign_id
  where e.viewer_user_id=r.created_by
    and c.subject_type='market_post' and c.subject_id=r.post_id
    and e.event_type in ('qualified_click','profile_view','save')
    and e.created_at>=clock_timestamp()-make_interval(days=>coalesce(days_value,30))
  order by e.created_at desc limit 1;

  if campaign_value is null then return false; end if;
  dedupe_value:=md5(campaign_value::text||':'||r.created_by::text||':accept:'||r.id::text);
  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,dedupe_key,metadata
  ) values(
    campaign_value,r.created_by,'accept','direct',0,dedupe_value,
    jsonb_build_object('market_response_id',r.id,'market_post_id',r.post_id)
  )
  on conflict(dedupe_key) do nothing returning id into inserted_id;
  return inserted_id is not null;
end $$;

create or replace function public.record_market_transaction_ad_conversion(p_post uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
  campaign_value uuid;
  days_value integer;
  dedupe_value text;
  inserted_id uuid;
begin
  if not exists(
    select 1 from public.market_posts p
    where p.id=p_post and p.status='completed'
      and (public.is_company_member(p.company_id) or public.is_admin())
  ) then return false; end if;

  select * into r from public.market_responses
  where post_id=p_post and status='accepted'
  order by updated_at desc limit 1;
  if r.id is null then return false; end if;

  select attribution_days into days_value from public.advertising_settings where id=1;
  select c.id into campaign_value
  from public.ad_events e
  join public.ad_campaigns c on c.id=e.campaign_id
  where e.viewer_user_id=r.created_by
    and c.subject_type='market_post' and c.subject_id=p_post
    and e.event_type in ('qualified_click','profile_view','save')
    and e.created_at>=clock_timestamp()-make_interval(days=>coalesce(days_value,30))
  order by e.created_at desc limit 1;

  if campaign_value is null then return false; end if;
  dedupe_value:=md5(campaign_value::text||':'||r.created_by::text||':transaction:'||p_post::text);
  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,dedupe_key,metadata
  ) values(
    campaign_value,r.created_by,'transaction','transaction',0,dedupe_value,
    jsonb_build_object('market_response_id',r.id,'market_post_id',p_post)
  )
  on conflict(dedupe_key) do nothing returning id into inserted_id;
  return inserted_id is not null;
end $$;

create or replace function public.record_job_application_ad_accept(p_application uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  a public.job_applications;
  j public.job_postings;
  campaign_value uuid;
  days_value integer;
  dedupe_value text;
  inserted_id uuid;
begin
  select * into a from public.job_applications where id=p_application;
  if a.id is null or a.status<>'accepted' then return false; end if;
  select * into j from public.job_postings where id=a.job_id;
  if j.id is null or not (public.is_company_member(j.company_id) or public.is_admin()) then return false; end if;

  select attribution_days into days_value from public.advertising_settings where id=1;
  select c.id into campaign_value
  from public.ad_events e
  join public.ad_campaigns c on c.id=e.campaign_id
  where e.viewer_user_id=a.applicant_id
    and c.subject_type='job_posting' and c.subject_id=a.job_id
    and e.event_type in ('qualified_click','profile_view','save')
    and e.created_at>=clock_timestamp()-make_interval(days=>coalesce(days_value,30))
  order by e.created_at desc limit 1;

  if campaign_value is null then return false; end if;
  dedupe_value:=md5(campaign_value::text||':'||a.applicant_id::text||':accept:'||a.id::text);
  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,dedupe_key,metadata
  ) values(
    campaign_value,a.applicant_id,'accept','direct',0,dedupe_value,
    jsonb_build_object('job_application_id',a.id,'job_id',a.job_id)
  )
  on conflict(dedupe_key) do nothing returning id into inserted_id;
  return inserted_id is not null;
end $$;

revoke execute on function public.record_market_response_ad_accept(uuid),
  public.record_market_transaction_ad_conversion(uuid),
  public.record_job_application_ad_accept(uuid)
from public,anon,authenticated;

grant execute on function public.record_market_response_ad_accept(uuid),
  public.record_market_transaction_ad_conversion(uuid),
  public.record_job_application_ad_accept(uuid)
to authenticated;

commit;
