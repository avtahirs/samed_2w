-- WEONDU Akış — optional public cover media for published content
begin;

alter table public.content_posts
  add column if not exists cover_media_path text,
  add column if not exists cover_media_type text;

alter table public.content_posts
  drop constraint if exists content_posts_cover_media_type_check;
alter table public.content_posts
  add constraint content_posts_cover_media_type_check
  check (cover_media_type is null or cover_media_type in ('image','video','document'));

insert into storage.buckets(id,name,public)
values('content-media','content-media',true)
on conflict(id) do update set public=true;

drop policy if exists content_media_insert on storage.objects;
create policy content_media_insert on storage.objects
for insert to authenticated
with check (
  bucket_id='content-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

drop policy if exists content_media_delete on storage.objects;
create policy content_media_delete on storage.objects
for delete to authenticated
using (
  bucket_id='content-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

create or replace function public.create_content_post_v2(
  p_content_kind text,p_title text,p_body text,p_related_market_post uuid,p_related_job uuid,
  p_cover_media_path text,p_cover_media_type text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare r public.user_role; c uuid; author_label text; author_type text; v uuid;
begin
  select role,full_name into r,author_label from public.profiles where id=auth.uid() and is_active for update;
  if r is null or r='admin' then raise exception 'posting account required'; end if;
  if p_content_kind not in ('insight','how_to','technology','career','opportunity','case') then raise exception 'invalid content kind'; end if;
  if p_title is null or char_length(trim(p_title)) not between 3 and 180 then raise exception 'invalid title'; end if;
  if p_body is null or char_length(trim(p_body)) not between 10 and 5000 then raise exception 'invalid body'; end if;
  if num_nonnulls(p_related_market_post,p_related_job)>1 then raise exception 'single related opportunity only'; end if;

  if p_cover_media_path is not null then
    if p_cover_media_type not in ('image','video','document')
       or split_part(p_cover_media_path,'/',1)<>auth.uid()::text
       or not exists(select 1 from storage.objects o where o.bucket_id='content-media' and o.name=p_cover_media_path and o.owner_id=auth.uid()::text)
    then raise exception 'invalid content media'; end if;
  elsif p_cover_media_type is not null then
    raise exception 'media type without media';
  end if;

  if r='professional' then
    if not exists(select 1 from public.professional_profiles pp where pp.user_id=auth.uid()) then raise exception 'professional profile required'; end if;
    author_type:='professional'; c:=null;
    if p_related_market_post is not null or p_related_job is not null then raise exception 'professional posts cannot attach company opportunities'; end if;
    if author_label is null or char_length(trim(author_label))<2 then raise exception 'profile name required'; end if;
  elsif r in ('customer','provider') then
    author_type:='company';
    select cm.company_id,co.name into c,author_label from public.company_members cm
    join public.companies co on co.id=cm.company_id and co.is_active
    where cm.user_id=auth.uid() limit 1;
    if c is null then raise exception 'company required'; end if;
    if p_related_market_post is not null and not exists(
      select 1 from public.market_posts mp where mp.id=p_related_market_post and mp.company_id=c and mp.status in ('active','published')
    ) then raise exception 'related opportunity not owned or unavailable'; end if;
    if p_related_job is not null and not exists(
      select 1 from public.job_postings j where j.id=p_related_job and j.company_id=c and j.status='published'
    ) then raise exception 'related job not owned or unavailable'; end if;
  else raise exception 'posting account required'; end if;

  insert into public.content_posts(
    author_user_id,company_id,author_kind,author_name,content_kind,title,body,
    related_market_post_id,related_job_id,cover_media_path,cover_media_type
  ) values(
    auth.uid(),c,author_type,trim(author_label),p_content_kind,trim(p_title),trim(p_body),
    p_related_market_post,p_related_job,p_cover_media_path,p_cover_media_type
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'content_post_created','content_post',v,
    jsonb_build_object('author_kind',author_type,'content_kind',p_content_kind,'company_id',c,'has_media',p_cover_media_path is not null));
  return v;
end $$;

revoke execute on function public.create_content_post_v2(text,text,text,uuid,uuid,text,text) from public,anon;
grant execute on function public.create_content_post_v2(text,text,text,uuid,uuid,text,text) to authenticated;

drop function if exists public.public_content_feed(integer,text,text);
create function public.public_content_feed(p_limit integer default 40,p_kind text default null,p_query text default null)
returns table(
  id uuid,author_kind text,author_name text,content_kind text,title text,body text,
  related_market_post_id uuid,related_job_id uuid,published_at timestamptz,
  cover_media_path text,cover_media_type text
)
language sql stable security definer set search_path=public
as $$
  select p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
         p.related_market_post_id,p.related_job_id,p.published_at,p.cover_media_path,p.cover_media_type
  from public.content_posts p
  where p.status='published'
    and (p_kind is null or p_kind='' or p.content_kind=p_kind)
    and (p_query is null or trim(p_query)='' or p.title ilike '%'||trim(p_query)||'%' or p.body ilike '%'||trim(p_query)||'%' or p.author_name ilike '%'||trim(p_query)||'%')
  order by p.published_at desc
  limit least(greatest(coalesce(p_limit,40),1),100)
$$;

revoke execute on function public.public_content_feed(integer,text,text) from public;
grant execute on function public.public_content_feed(integer,text,text) to anon,authenticated;

commit;