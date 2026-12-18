begin;

-- Keep sponsored delivery optional and non-blocking for the main page.
-- The database applies the admin-configured sponsored share cap in one call.

create or replace function public.public_active_ad_slots(
  p_surface text,
  p_limit integer default 6,
  p_query text default null,
  p_organic_count integer default 10
) returns table(
  campaign_id uuid,product_code text,sponsor_label text,subject_type text,subject_id uuid,
  title text,subtitle text,city text,advertiser_name text,action_path text,rank_score numeric
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  cap integer;
  floor_score integer;
  sponsored_share integer;
  share_based_cap integer;
  effective_limit integer;
begin
  if p_surface not in ('discover','feed','search','work') then
    raise exception 'invalid advertising surface';
  end if;

  select frequency_cap_daily,quality_floor,sponsored_share_percent
  into cap,floor_score,sponsored_share
  from public.advertising_settings where id=1;

  share_based_cap:=greatest(
    1,
    floor(
      (greatest(coalesce(p_organic_count,0),1)::numeric * sponsored_share)
      / greatest(1,100-sponsored_share)
    )::integer
  );
  effective_limit:=least(greatest(coalesce(p_limit,1),1),share_based_cap,20);

  return query
  with subjects as (
    select 'market_post'::text subject_type,m.id subject_id,m.title,
      concat_ws(' · ',m.category,m.kind)::text subtitle,m.city,co.name advertiser_name,
      ('/firsatlar/'||m.id::text)::text action_path
    from public.market_posts m
    join public.companies co on co.id=m.company_id
    where m.status='active'

    union all

    select 'content_post',p.id,p.title,p.author_name,null::text,p.author_name,
      ('/akis?post='||p.id::text)::text
    from public.content_posts p
    where p.status='published'

    union all

    select 'job_posting',j.id,j.title,j.category,j.city,co.name,
      ('/work/jobs/'||j.id::text)::text
    from public.job_postings j
    join public.companies co on co.id=j.company_id
    where j.status='published'

    union all

    select 'company',co.id,co.name,co.sector,co.city,co.name,
      ('/sirket/'||co.id::text)::text
    from public.companies co
    where co.is_active

    union all

    select 'professional_profile',pp.user_id,pr.full_name,pp.headline,pp.city,pr.full_name,
      ('/work/professionals/'||pp.user_id::text)::text
    from public.professional_profiles pp
    join public.profiles pr on pr.id=pp.user_id and pr.is_active
  )
  select c.id,c.product_code,
    case when c.product_code='boost' then 'Öne Çıkan' else 'Sponsorlu' end,
    c.subject_type,c.subject_id,su.title,su.subtitle,su.city,su.advertiser_name,su.action_path,
    (c.quality_score+r.relevance+least(15,c.unit_price_credits))::numeric
  from public.ad_campaigns c
  join public.advertising_products ap on ap.code=c.product_code and ap.is_active
  join subjects su on su.subject_type=c.subject_type and su.subject_id=c.subject_id
  cross join lateral (
    select public.ad_viewer_relevance_score(
      c.target_countries,c.target_cities,c.target_sectors,c.target_categories,c.target_keywords,p_query
    ) relevance
  ) r
  where c.status='active'
    and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()
    and p_surface=any(c.placements)
    and c.quality_score>=floor_score
    and r.relevance>=0
    and (auth.uid() is null or c.owner_user_id is distinct from auth.uid())
    and (auth.uid() is null or c.owner_company_id is null or not public.is_company_member(c.owner_company_id))
    and (
      auth.uid() is null
      or (
        select count(*) from public.ad_events e
        where e.campaign_id=c.id
          and e.viewer_user_id=auth.uid()
          and e.event_type='impression'
          and e.created_at>=date_trunc('day',clock_timestamp())
      )<cap
    )
  order by 11 desc,c.created_at desc
  limit effective_limit;
end $$;

revoke execute on function public.public_active_ad_slots(text,integer,text,integer)
from public,anon,authenticated;
grant execute on function public.public_active_ad_slots(text,integer,text,integer)
to anon,authenticated;

commit;
