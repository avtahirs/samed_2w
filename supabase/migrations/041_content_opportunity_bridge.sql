-- WEONDU Akış — bidirectional Content Into Opportunity bridge
begin;

drop function if exists public.public_content_feed(integer,text,text);
create function public.public_content_feed(
  p_limit integer default 40,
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
  target_kind text
)
language sql
stable
security definer
set search_path=public
as $$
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
    ),'[]'::jsonb),
    case when mp.id is not null then 'market' when j.id is not null then 'job' else null end,
    coalesce(mp.title,j.title),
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
      when j.id is not null then concat_ws(' · ',c.name,j.category,j.employment_type,j.workplace_type)
      else null
    end,
    coalesce(mp.city,j.city),
    coalesce(mp.status,j.status),
    case when mp.commercial_model in ('fixed_price','starting_from') then mp.price else null end,
    case when mp.commercial_model in ('fixed_price','starting_from') then mp.currency else null end,
    mp.commercial_model,
    coalesce(mp.kind,j.employment_type)
  from public.content_posts p
  left join public.market_posts mp on mp.id=p.related_market_post_id
  left join public.job_postings j on j.id=p.related_job_id
  left join public.companies c on c.id=j.company_id
  where p.status='published'
    and (p_kind is null or p_kind='' or p.content_kind=p_kind)
    and (
      p_query is null or trim(p_query)=''
      or p.title ilike '%'||trim(p_query)||'%'
      or p.body ilike '%'||trim(p_query)||'%'
      or p.author_name ilike '%'||trim(p_query)||'%'
      or mp.title ilike '%'||trim(p_query)||'%'
      or j.title ilike '%'||trim(p_query)||'%'
    )
  order by p.published_at desc
  limit least(greatest(coalesce(p_limit,40),1),100)
$$;

revoke execute on function public.public_content_feed(integer,text,text) from public;
grant execute on function public.public_content_feed(integer,text,text) to anon,authenticated;

create or replace function public.public_related_content(
  p_market uuid default null,
  p_job uuid default null,
  p_limit integer default 6
) returns table(
  id uuid,
  author_kind text,
  author_name text,
  content_kind text,
  title text,
  body_excerpt text,
  published_at timestamptz,
  cover_media_path text,
  cover_media_type text
)
language sql
stable
security definer
set search_path=public
as $$
  select
    p.id,p.author_kind,p.author_name,p.content_kind,p.title,
    left(p.body,280),
    p.published_at,p.cover_media_path,p.cover_media_type
  from public.content_posts p
  where p.status='published'
    and num_nonnulls(p_market,p_job)=1
    and (
      (p_market is not null and p.related_market_post_id=p_market)
      or (p_job is not null and p.related_job_id=p_job)
    )
  order by p.published_at desc
  limit least(greatest(coalesce(p_limit,6),1),12)
$$;

revoke execute on function public.public_related_content(uuid,uuid,integer) from public;
grant execute on function public.public_related_content(uuid,uuid,integer) to anon,authenticated;

commit;
