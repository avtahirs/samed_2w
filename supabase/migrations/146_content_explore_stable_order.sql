-- WEONDU Akış — quick actions must not reshuffle the visible grid
begin;

create or replace function public.public_content_explore_feed(
  p_limit integer default 60,
  p_mode text default 'for_you',
  p_kind text default null,
  p_query text default null
) returns table(
  id uuid,
  author_kind text,
  author_name text,
  content_kind text,
  title text,
  body text,
  related_market_post_id uuid,
  related_job_id uuid,
  published_at timestamptz,
  cover_media_path text,
  cover_media_type text,
  media jsonb,
  target_type text,
  target_title text,
  target_subtitle text,
  target_city text,
  target_status text,
  target_price numeric,
  target_currency text,
  target_commercial_model text,
  target_kind text,
  author_sector text,
  save_count bigint,
  is_followed boolean,
  has_video boolean
)
language sql
stable
security definer
set search_path=public
as $$
  with viewer as (
    select
      auth.uid() as uid,
      coalesce(
        (
          select nullif(trim(c.sector),'')
          from public.company_members cm
          join public.companies c on c.id=cm.company_id and c.is_active
          where cm.user_id=auth.uid()
          limit 1
        ),
        (
          select nullif(trim(pp.skills[1]),'')
          from public.professional_profiles pp
          where pp.user_id=auth.uid()
        ),
        (
          select nullif(trim(pr.job_title),'')
          from public.profiles pr
          where pr.id=auth.uid()
        )
      ) as sector,
      coalesce((select up.business_interests from public.user_personalization_preferences up where up.user_id=auth.uid()),'{}'::text[]) as business_interests,
      coalesce((select up.hobbies from public.user_personalization_preferences up where up.user_id=auth.uid()),'{}'::text[]) as hobbies,
      coalesce((select up.favorite_topics from public.user_personalization_preferences up where up.user_id=auth.uid()),'{}'::text[]) as favorite_topics,
      coalesce((select up.business_weight from public.user_personalization_preferences up where up.user_id=auth.uid()),3) as business_weight,
      coalesce((select up.hobby_weight from public.user_personalization_preferences up where up.user_id=auth.uid()),4) as hobby_weight,
      coalesce((select up.favorite_weight from public.user_personalization_preferences up where up.user_id=auth.uid()),4) as favorite_weight
  ),
  ranked as (
    select
      p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
      p.related_market_post_id,p.related_job_id,p.published_at,p.cover_media_path,p.cover_media_type,
      coalesce((
        select jsonb_agg(
          jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order)
          order by m.sort_order
        )
        from public.content_post_media m
        where m.post_id=p.id
      ),'[]'::jsonb) as media,
      case when mp.id is not null then 'market' when j.id is not null then 'job' else null end as target_type,
      coalesce(mp.title,j.title) as target_title,
      case
        when mp.id is not null then concat_ws(' · ',
          case mp.kind
            when 'goods_demand' then 'Ürün Talebi'
            when 'goods_supply' then 'Ürün Sunumu'
            when 'service_demand' then 'Hizmet Talebi'
            when 'service_supply' then 'Hizmet Sunumu'
          end,
          mp.category,
          nullif(mp.country,'')
        )
        when j.id is not null then concat_ws(' · ',jc.name,j.category,j.employment_type,j.workplace_type)
        else null
      end as target_subtitle,
      coalesce(mp.city,j.city) as target_city,
      coalesce(mp.status,j.status) as target_status,
      case when mp.commercial_model in ('fixed_price','starting_from') then mp.price else null end as target_price,
      case when mp.commercial_model in ('fixed_price','starting_from') then mp.currency else null end as target_currency,
      mp.commercial_model as target_commercial_model,
      coalesce(mp.kind,j.employment_type) as target_kind,
      coalesce(nullif(trim(ac.sector),''),nullif(trim(app.skills[1]),''),nullif(trim(ap.job_title),'')) as author_sector,
      (select count(*) from public.content_saves cs where cs.post_id=p.id) as save_count,
      exists(
        select 1
        from public.content_follows f
        where f.follower_user_id=auth.uid()
          and (
            (p.author_kind='company' and f.target_company_id=p.company_id)
            or
            (p.author_kind='professional' and f.target_user_id=p.author_user_id)
          )
      ) as is_followed,
      (
        p.cover_media_type='video'
        or exists(select 1 from public.content_post_media vm where vm.post_id=p.id and vm.media_type='video')
      ) as has_video,
      v.sector as viewer_sector,
      (
        coalesce((
          select count(*) * v.business_weight
          from unnest(v.business_interests) term
          where lower(concat_ws(' ',p.title,p.body,p.author_name,ac.sector,mp.title,mp.category,j.title,j.category))
                like '%'||lower(term)||'%'
        ),0)
        +
        coalesce((
          select count(*) * v.hobby_weight
          from unnest(v.hobbies) term
          where lower(concat_ws(' ',p.title,p.body,p.author_name,ac.sector,mp.title,mp.category,j.title,j.category))
                like '%'||lower(term)||'%'
        ),0)
        +
        coalesce((
          select count(*) * v.favorite_weight
          from unnest(v.favorite_topics) term
          where lower(concat_ws(' ',p.title,p.body,p.author_name,ac.sector,mp.title,mp.category,j.title,j.category))
                like '%'||lower(term)||'%'
        ),0)
      )::integer as personalization_score
    from public.content_posts p
    cross join viewer v
    left join public.market_posts mp on mp.id=p.related_market_post_id
    left join public.job_postings j on j.id=p.related_job_id
    left join public.companies jc on jc.id=j.company_id
    left join public.companies ac on ac.id=p.company_id
    left join public.profiles ap on ap.id=p.author_user_id
    left join public.professional_profiles app on app.user_id=p.author_user_id
    where p.status='published'
      and (p_kind is null or p_kind='' or p.content_kind=p_kind)
      and (
        p_query is null or trim(p_query)=''
        or p.title ilike '%'||trim(p_query)||'%'
        or p.body ilike '%'||trim(p_query)||'%'
        or p.author_name ilike '%'||trim(p_query)||'%'
        or coalesce(ac.sector,'') ilike '%'||trim(p_query)||'%'
        or coalesce(mp.title,'') ilike '%'||trim(p_query)||'%'
        or coalesce(j.title,'') ilike '%'||trim(p_query)||'%'
      )
  )
  select
    r.id,r.author_kind,r.author_name,r.content_kind,r.title,r.body,
    r.related_market_post_id,r.related_job_id,r.published_at,r.cover_media_path,r.cover_media_type,
    r.media,r.target_type,r.target_title,r.target_subtitle,r.target_city,r.target_status,
    r.target_price,r.target_currency,r.target_commercial_model,r.target_kind,
    r.author_sector,r.save_count,r.is_followed,r.has_video
  from ranked r
  where
    case coalesce(nullif(p_mode,''),'for_you')
      when 'following' then r.is_followed
      when 'sector' then r.viewer_sector is not null
        and r.author_sector is not null
        and (
          lower(r.author_sector)=lower(r.viewer_sector)
          or lower(r.author_sector) like '%'||lower(r.viewer_sector)||'%'
          or lower(r.viewer_sector) like '%'||lower(r.author_sector)||'%'
        )
      when 'video' then r.has_video
      else true
    end
  order by
    case when p_mode='following' then r.published_at end desc,
    case when p_mode='sector' then r.published_at end desc,
    case when p_mode='popular' then r.save_count end desc,
    case when p_mode='video' then r.published_at end desc,
    case when coalesce(nullif(p_mode,''),'for_you')='for_you' then r.personalization_score end desc,
    case when coalesce(nullif(p_mode,''),'for_you')='for_you'
      and r.viewer_sector is not null
      and r.author_sector is not null
      and (
        lower(r.author_sector)=lower(r.viewer_sector)
        or lower(r.author_sector) like '%'||lower(r.viewer_sector)||'%'
        or lower(r.viewer_sector) like '%'||lower(r.author_sector)||'%'
      )
      then 1 else 0 end desc,
    r.published_at desc,
    r.id asc
  limit least(greatest(coalesce(p_limit,60),1),100)
$$;

revoke execute on function public.public_content_explore_feed(integer,text,text,text) from public;
grant execute on function public.public_content_explore_feed(integer,text,text,text) to anon,authenticated;

commit;
