begin;

create or replace function public.ad_viewer_relevance_score(
  p_countries text[],p_cities text[],p_sectors text[],p_categories text[],p_keywords text[],p_query text
) returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare
  company_value uuid;
  city_value text;
  country_value text;
  sector_value text;
  headline_value text;
  skills_value text;
  interests text:='';
  haystack text;
  score integer:=0;
begin
  if auth.uid() is null then
    if cardinality(coalesce(p_countries,'{}'))>0
       or cardinality(coalesce(p_cities,'{}'))>0
       or cardinality(coalesce(p_sectors,'{}'))>0
       or cardinality(coalesce(p_categories,'{}'))>0
       or cardinality(coalesce(p_keywords,'{}'))>0
    then return -1; end if;
    return 0;
  end if;

  company_value:=public.current_company_id();

  select
    coalesce(pp.city,co.city),
    coalesce(pp.country,co.country,'TÜRKİYE'),
    co.sector,
    pp.headline,
    array_to_string(coalesce(pp.skills,'{}'::text[]),' ')
  into city_value,country_value,sector_value,headline_value,skills_value
  from public.profiles pr
  left join public.professional_profiles pp on pp.user_id=pr.id
  left join public.companies co on co.id=company_value
  where pr.id=auth.uid()
  limit 1;

  if company_value is not null then
    select coalesce(string_agg(concat_ws(' ',s.name,s.query_text,s.category,s.city),' '),'')
    into interests
    from public.saved_searches s
    where s.company_id=company_value and s.is_active;

    interests:=interests||' '||coalesce((
      select string_agg(concat_ws(' ',x.title,x.category,x.description),' ')
      from (
        select m.title,m.category,m.description
        from public.market_posts m
        where m.company_id=company_value
        order by m.created_at desc
        limit 20
      ) x
    ),'');
  end if;

  haystack:=lower(concat_ws(' ',
    city_value,country_value,sector_value,headline_value,skills_value,interests,coalesce(p_query,'')
  ));

  if cardinality(coalesce(p_countries,'{}'))>0 then
    if not exists(select 1 from unnest(p_countries) x where lower(trim(x))=lower(trim(coalesce(country_value,''))))
    then return -1; end if;
    score:=score+18;
  end if;

  if cardinality(coalesce(p_cities,'{}'))>0 then
    if not exists(select 1 from unnest(p_cities) x where lower(trim(x))=lower(trim(coalesce(city_value,''))))
    then return -1; end if;
    score:=score+12;
  end if;

  if cardinality(coalesce(p_sectors,'{}'))>0 then
    if not exists(select 1 from unnest(p_sectors) x
      where lower(trim(coalesce(sector_value,''))) like '%'||lower(trim(x))||'%'
         or lower(trim(x)) like '%'||lower(trim(coalesce(sector_value,'')))||'%')
    then return -1; end if;
    score:=score+20;
  end if;

  if cardinality(coalesce(p_categories,'{}'))>0 then
    if not exists(select 1 from unnest(p_categories) x
      where char_length(trim(x))>=2 and haystack like '%'||lower(trim(x))||'%')
    then return -1; end if;
    score:=score+20;
  end if;

  if cardinality(coalesce(p_keywords,'{}'))>0 then
    if not exists(select 1 from unnest(p_keywords) x
      where char_length(trim(x))>=2 and haystack like '%'||lower(trim(x))||'%')
    then return -1; end if;
    score:=score+15;
  end if;

  if nullif(trim(coalesce(p_query,'')),'') is not null then score:=score+5; end if;
  return score;
end $$;

create or replace function public.public_active_ad_slots(
  p_surface text,p_limit integer default 6,p_query text default null
) returns table(
  campaign_id uuid,product_code text,sponsor_label text,subject_type text,subject_id uuid,
  title text,subtitle text,city text,advertiser_name text,action_path text,rank_score numeric
)
language plpgsql stable security definer
set search_path=public
as $$
declare cap integer;
declare floor_score integer;
begin
  if p_surface not in ('discover','feed','search','work') then raise exception 'invalid advertising surface'; end if;
  select frequency_cap_daily,quality_floor into cap,floor_score from public.advertising_settings where id=1;

  return query
  with subjects as (
    select 'market_post'::text subject_type,m.id subject_id,m.title,
      concat_ws(' · ',m.category,m.kind)::text subtitle,m.city,co.name advertiser_name,
      ('/firsatlar/'||m.id::text)::text action_path
    from public.market_posts m join public.companies co on co.id=m.company_id where m.status='active'
    union all
    select 'content_post',p.id,p.title,p.author_name,null::text,p.author_name,('/akis?post='||p.id::text)::text
    from public.content_posts p where p.status='published'
    union all
    select 'job_posting',j.id,j.title,j.category,j.city,co.name,('/work/jobs/'||j.id::text)::text
    from public.job_postings j join public.companies co on co.id=j.company_id where j.status='published'
    union all
    select 'company',co.id,co.name,co.sector,co.city,co.name,('/sirket/'||co.id::text)::text
    from public.companies co where co.is_active
    union all
    select 'professional_profile',pp.user_id,pr.full_name,pp.headline,pp.city,pr.full_name,
      ('/work/professionals/'||pp.user_id::text)::text
    from public.professional_profiles pp join public.profiles pr on pr.id=pp.user_id and pr.is_active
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
    and (auth.uid() is null or (select count(*) from public.ad_events e
      where e.campaign_id=c.id and e.viewer_user_id=auth.uid() and e.event_type='impression'
      and e.created_at>=date_trunc('day',clock_timestamp()))<cap)
  order by 11 desc,c.created_at desc
  limit least(greatest(coalesce(p_limit,6),1),20);
end $$;

revoke execute on function public.ad_viewer_relevance_score(text[],text[],text[],text[],text[],text)
from public,anon,authenticated;

commit;
