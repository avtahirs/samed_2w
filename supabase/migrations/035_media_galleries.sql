-- WEONDU media galleries — multi-file presentations and Akış posts
begin;

create table if not exists public.market_post_media(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.market_posts(id) on delete cascade,
  storage_path text not null unique,
  media_type text not null check(media_type in ('image','video','document')),
  sort_order smallint not null check(sort_order between 0 and 7),
  created_at timestamptz not null default now(),
  unique(post_id,sort_order)
);

create table if not exists public.content_post_media(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.content_posts(id) on delete cascade,
  storage_path text not null unique,
  media_type text not null check(media_type in ('image','video','document')),
  sort_order smallint not null check(sort_order between 0 and 7),
  created_at timestamptz not null default now(),
  unique(post_id,sort_order)
);

create index if not exists market_post_media_post_idx on public.market_post_media(post_id,sort_order);
create index if not exists content_post_media_post_idx on public.content_post_media(post_id,sort_order);

alter table public.market_post_media enable row level security;
alter table public.content_post_media enable row level security;

drop policy if exists market_post_media_owner_read on public.market_post_media;
create policy market_post_media_owner_read on public.market_post_media
for select to authenticated
using((select public.is_admin()) or public.owns_market_post(post_id));

drop policy if exists content_post_media_owner_read on public.content_post_media;
create policy content_post_media_owner_read on public.content_post_media
for select to authenticated
using(
  (select public.is_admin())
  or exists(
    select 1 from public.content_posts p
    where p.id=content_post_media.post_id and p.author_user_id=(select auth.uid())
  )
);

revoke all on public.market_post_media,public.content_post_media from anon,authenticated;
grant select on public.market_post_media,public.content_post_media to authenticated;

create or replace function public.create_market_post_v3(
  p_kind text,p_category text,p_title text,p_description text,p_quantity numeric,p_unit text,
  p_city text,p_delivery_date date,p_offer_deadline date,p_media_paths text[],p_media_types text[]
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  c uuid; v uuid; media_count integer; i integer;
  cover_path text; cover_type text;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;

  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  if p_kind not in ('goods_demand','goods_supply','service_demand','service_supply')
    or p_category is null or char_length(trim(p_category)) not between 2 and 120
    or p_title is null or char_length(trim(p_title)) not between 3 and 220
    or p_description is null or char_length(trim(p_description)) not between 10 and 8000
    or (p_quantity is not null and p_quantity<=0)
    or char_length(coalesce(p_unit,''))>40
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or (p_offer_deadline is not null and p_offer_deadline<current_date)
  then raise exception 'invalid market post'; end if;

  media_count:=coalesce(cardinality(p_media_paths),0);
  if media_count<>coalesce(cardinality(p_media_types),0) or media_count>8 then
    raise exception 'invalid media set';
  end if;

  if media_count>0 then
    for i in 1..media_count loop
      if p_media_types[i] not in ('image','video','document')
        or p_media_paths[i] is null
        or split_part(p_media_paths[i],'/',1)<>auth.uid()::text
        or not exists(
          select 1 from storage.objects o
          where o.bucket_id='opportunity-media'
            and o.name=p_media_paths[i]
            and o.owner_id=auth.uid()::text
        )
      then raise exception 'invalid opportunity media'; end if;
    end loop;
    cover_path:=p_media_paths[1];
    cover_type:=p_media_types[1];
  end if;

  insert into public.market_posts(
    operation_id,company_id,created_by,kind,category,title,description,quantity,unit,city,delivery_date,offer_deadline,
    cover_media_path,cover_media_type
  ) values(
    gen_random_uuid(),c,auth.uid(),p_kind,trim(p_category),trim(p_title),trim(p_description),p_quantity,
    nullif(trim(coalesce(p_unit,'')),''),trim(p_city),p_delivery_date,p_offer_deadline,cover_path,cover_type
  ) returning id into v;

  if media_count>0 then
    for i in 1..media_count loop
      insert into public.market_post_media(post_id,storage_path,media_type,sort_order)
      values(v,p_media_paths[i],p_media_types[i],i-1);
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_post_created','market_post',v,
    jsonb_build_object('kind',p_kind,'media_count',media_count));

  return v;
end $$;

create or replace function public.create_content_post_v3(
  p_content_kind text,p_title text,p_body text,p_related_market_post uuid,p_related_job uuid,
  p_media_paths text[],p_media_types text[]
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  r public.user_role; c uuid; author_label text; author_type text; v uuid;
  media_count integer; i integer; cover_path text; cover_type text;
begin
  select role,full_name into r,author_label
  from public.profiles where id=auth.uid() and is_active for update;

  if r is null or r='admin' then raise exception 'posting account required'; end if;
  if p_content_kind not in ('insight','how_to','technology','career','opportunity','case') then raise exception 'invalid content kind'; end if;
  if p_title is null or char_length(trim(p_title)) not between 3 and 180 then raise exception 'invalid title'; end if;
  if p_body is null or char_length(trim(p_body)) not between 10 and 5000 then raise exception 'invalid body'; end if;
  if num_nonnulls(p_related_market_post,p_related_job)>1 then raise exception 'single related opportunity only'; end if;

  media_count:=coalesce(cardinality(p_media_paths),0);
  if media_count<>coalesce(cardinality(p_media_types),0) or media_count>8 then
    raise exception 'invalid media set';
  end if;

  if media_count>0 then
    for i in 1..media_count loop
      if p_media_types[i] not in ('image','video','document')
        or p_media_paths[i] is null
        or split_part(p_media_paths[i],'/',1)<>auth.uid()::text
        or not exists(
          select 1 from storage.objects o
          where o.bucket_id='content-media'
            and o.name=p_media_paths[i]
            and o.owner_id=auth.uid()::text
        )
      then raise exception 'invalid content media'; end if;
    end loop;
    cover_path:=p_media_paths[1];
    cover_type:=p_media_types[1];
  end if;

  if r='professional' then
    if not exists(select 1 from public.professional_profiles pp where pp.user_id=auth.uid())
    then raise exception 'professional profile required'; end if;
    author_type:='professional'; c:=null;
    if p_related_market_post is not null or p_related_job is not null
    then raise exception 'professional posts cannot attach company opportunities'; end if;
    if author_label is null or char_length(trim(author_label))<2
    then raise exception 'profile name required'; end if;
  elsif r in ('customer','provider') then
    author_type:='company';
    select cm.company_id,co.name into c,author_label
    from public.company_members cm
    join public.companies co on co.id=cm.company_id and co.is_active
    where cm.user_id=auth.uid() limit 1;
    if c is null then raise exception 'company required'; end if;

    if p_related_market_post is not null and not exists(
      select 1 from public.market_posts mp
      where mp.id=p_related_market_post and mp.company_id=c and mp.status='active'
    ) then raise exception 'related opportunity not owned or unavailable'; end if;

    if p_related_job is not null and not exists(
      select 1 from public.job_postings j
      where j.id=p_related_job and j.company_id=c and j.status='published'
    ) then raise exception 'related job not owned or unavailable'; end if;
  else
    raise exception 'posting account required';
  end if;

  insert into public.content_posts(
    author_user_id,company_id,author_kind,author_name,content_kind,title,body,
    related_market_post_id,related_job_id,cover_media_path,cover_media_type
  ) values(
    auth.uid(),c,author_type,trim(author_label),p_content_kind,trim(p_title),trim(p_body),
    p_related_market_post,p_related_job,cover_path,cover_type
  ) returning id into v;

  if media_count>0 then
    for i in 1..media_count loop
      insert into public.content_post_media(post_id,storage_path,media_type,sort_order)
      values(v,p_media_paths[i],p_media_types[i],i-1);
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'content_post_created','content_post',v,
    jsonb_build_object('author_kind',author_type,'content_kind',p_content_kind,'company_id',c,'media_count',media_count));

  return v;
end $$;

revoke execute on function public.create_market_post_v3(text,text,text,text,numeric,text,text,date,date,text[],text[]) from public,anon;
grant execute on function public.create_market_post_v3(text,text,text,text,numeric,text,text,date,date,text[],text[]) to authenticated;

revoke execute on function public.create_content_post_v3(text,text,text,uuid,uuid,text[],text[]) from public,anon;
grant execute on function public.create_content_post_v3(text,text,text,uuid,uuid,text[],text[]) to authenticated;

drop function if exists public.public_market_post_detail(uuid);
create function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,
  delivery_date date,offer_deadline date,published_at timestamptz,cover_media_path text,cover_media_type text,media jsonb
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
         p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.market_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.market_posts p where p.id=p_id and p.status='active'
$$;
revoke execute on function public.public_market_post_detail(uuid) from public;
grant execute on function public.public_market_post_detail(uuid) to anon,authenticated;

drop function if exists public.public_content_feed(integer,text,text);
create function public.public_content_feed(p_limit integer default 40,p_kind text default null,p_query text default null)
returns table(
  id uuid,author_kind text,author_name text,content_kind text,title text,body text,
  related_market_post_id uuid,related_job_id uuid,published_at timestamptz,
  cover_media_path text,cover_media_type text,media jsonb
)
language sql stable security definer set search_path=public
as $$
  select p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
         p.related_market_post_id,p.related_job_id,p.published_at,p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.content_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.content_posts p
  where p.status='published'
    and (p_kind is null or p_kind='' or p.content_kind=p_kind)
    and (p_query is null or trim(p_query)='' or p.title ilike '%'||trim(p_query)||'%' or p.body ilike '%'||trim(p_query)||'%' or p.author_name ilike '%'||trim(p_query)||'%')
  order by p.published_at desc
  limit least(greatest(coalesce(p_limit,40),1),100)
$$;
revoke execute on function public.public_content_feed(integer,text,text) from public;
grant execute on function public.public_content_feed(integer,text,text) to anon,authenticated;

drop function if exists public.saved_content_feed(integer);
create function public.saved_content_feed(p_limit integer default 100)
returns table(
  id uuid,author_kind text,author_name text,content_kind text,title text,body text,
  related_market_post_id uuid,related_job_id uuid,published_at timestamptz,saved_at timestamptz,
  cover_media_path text,cover_media_type text,media jsonb
)
language plpgsql stable security definer set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  return query
  select p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
         p.related_market_post_id,p.related_job_id,p.published_at,s.created_at,
         p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.content_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.content_saves s
  join public.content_posts p on p.id=s.post_id
  where s.user_id=auth.uid() and p.status='published'
  order by s.created_at desc
  limit least(greatest(coalesce(p_limit,100),1),100);
end $$;
revoke execute on function public.saved_content_feed(integer) from public,anon;
grant execute on function public.saved_content_feed(integer) to authenticated;

commit;
