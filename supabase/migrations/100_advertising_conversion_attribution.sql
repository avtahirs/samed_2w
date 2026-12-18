begin;

-- Attribute later commercial actions to the most recent qualified sponsored touch.
create or replace function public.record_attributed_ad_conversion(
  p_event_type text,p_subject_type text,p_subject_id uuid,p_reference_id text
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
  if auth.uid() is null or p_subject_id is null then return false; end if;
  if p_event_type not in ('connect','offer','accept','application','transaction') then return false; end if;
  if p_subject_type not in ('market_post','job_posting','content_post','company','professional_profile') then return false; end if;

  select attribution_days into days_value from public.advertising_settings where id=1;

  select c.id into campaign_value
  from public.ad_events e
  join public.ad_campaigns c on c.id=e.campaign_id
  where e.viewer_user_id=auth.uid()
    and c.subject_type=p_subject_type and c.subject_id=p_subject_id
    and e.event_type in ('qualified_click','profile_view','save')
    and e.created_at>=clock_timestamp()-make_interval(days=>coalesce(days_value,30))
  order by e.created_at desc
  limit 1;

  if campaign_value is null then return false; end if;

  dedupe_value:=md5(
    campaign_value::text||':'||auth.uid()::text||':'||p_event_type||':'||
    coalesce(p_reference_id,p_subject_id::text)
  );

  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,dedupe_key,metadata
  ) values(
    campaign_value,auth.uid(),p_event_type,
    case when p_event_type='transaction' then 'transaction' else 'direct' end,
    0,dedupe_value,jsonb_build_object(
      'attributed_subject_type',p_subject_type,
      'attributed_subject_id',p_subject_id,
      'reference_id',p_reference_id
    )
  )
  on conflict(dedupe_key) do nothing
  returning id into inserted_id;

  return inserted_id is not null;
end $$;

revoke execute on function public.record_attributed_ad_conversion(text,text,uuid,text)
from public,anon,authenticated;
grant execute on function public.record_attributed_ad_conversion(text,text,uuid,text)
to authenticated;

commit;
