begin;

create table if not exists public.content_posts(
  id uuid primary key default gen_random_uuid(),
  author_user_id uuid not null references public.profiles(id) on delete cascade,
  company_id uuid references public.companies(id) on delete cascade,
  author_kind text not null,
  author_name text not null,
  content_kind text not null,
  title text not null,
  body text not null,
  related_market_post_id uuid references public.market_posts(id) on delete set null,
  related_job_id uuid references public.job_postings(id) on delete set null,
  status text not null default 'published',
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint content_post_author_kind check(author_kind in ('company','professional')),
  constraint content_post_kind check(content_kind in ('insight','how_to','technology','career','opportunity','case')),
  constraint content_post_title_len check(char_length(title) between 3 and 180),
  constraint content_post_body_len check(char_length(body) between 10 and 5000),
  constraint content_post_author_name_len check(char_length(author_name) between 2 and 200),
  constraint content_post_single_target check(num_nonnulls(related_market_post_id,related_job_id)<=1),
  constraint content_post_status check(status in ('published','withdrawn'))
);

create table if not exists public.content_saves(
  user_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.content_posts(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(user_id,post_id)
);

create index if not exists content_posts_status_published_idx on public.content_posts(status,published_at desc);
create index if not exists content_posts_author_idx on public.content_posts(author_user_id,published_at desc);
create index if not exists content_posts_kind_idx on public.content_posts(content_kind,published_at desc);
create index if not exists content_saves_user_created_idx on public.content_saves(user_id,created_at desc);

alter table public.content_posts enable row level security;
alter table public.content_saves enable row level security;

drop policy if exists content_posts_self_read on public.content_posts;
create policy content_posts_self_read on public.content_posts
for select to authenticated using(
  public.is_active_user() and (author_user_id=auth.uid() or public.is_admin())
);

drop policy if exists content_saves_self_read on public.content_saves;
create policy content_saves_self_read on public.content_saves
for select to authenticated using(
  public.is_active_user() and user_id=auth.uid()
);

revoke all on public.content_posts,public.content_saves from anon,authenticated;
grant select on public.content_posts,public.content_saves to authenticated;

create or replace function public.create_content_post(
  p_content_kind text,
  p_title text,
  p_body text,
  p_related_market_post uuid,
  p_related_job uuid
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  r public.user_role;
  c uuid;
  author_label text;
  author_type text;
  v uuid;
begin
  select role,full_name into r,author_label
  from public.profiles
  where id=auth.uid() and is_active
  for update;

  if r is null or r='admin' then raise exception 'posting account required'; end if;
  if p_content_kind not in ('insight','how_to','technology','career','opportunity','case') then raise exception 'invalid content kind'; end if;
  if p_title is null or char_length(trim(p_title)) not between 3 and 180 then raise exception 'invalid title'; end if;
  if p_body is null or char_length(trim(p_body)) not between 10 and 5000 then raise exception 'invalid body'; end if;
  if num_nonnulls(p_related_market_post,p_related_job)>1 then raise exception 'single related opportunity only'; end if;

  if r='professional' then
    author_type:='professional';
    c:=null;
    if p_related_market_post is not null or p_related_job is not null then raise exception 'professional posts cannot attach company opportunities'; end if;
    if author_label is null or char_length(trim(author_label))<2 then raise exception 'profile name required'; end if;
  elsif r in ('customer','provider') then
    author_type:='company';
    select cm.company_id,co.name into c,author_label
    from public.company_members cm
    join public.companies co on co.id=cm.company_id and co.is_active
    where cm.user_id=auth.uid()
    limit 1;
    if c is null then raise exception 'company required'; end if;

    if p_related_market_post is not null and not exists(
      select 1 from public.market_posts mp
      where mp.id=p_related_market_post and mp.company_id=c and mp.status='published'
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
    related_market_post_id,related_job_id
  ) values(
    auth.uid(),c,author_type,trim(author_label),p_content_kind,trim(p_title),trim(p_body),
    p_related_market_post,p_related_job
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'content_post_created','content_post',v,
    jsonb_build_object('author_kind',author_type,'content_kind',p_content_kind,'company_id',c));

  return v;
end $$;

create or replace function public.withdraw_content_post(p_post uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  update public.content_posts
  set status='withdrawn',updated_at=clock_timestamp()
  where id=p_post and author_user_id=auth.uid() and status='published';
  if not found then raise exception 'post not available'; end if;
end $$;

create or replace function public.toggle_content_save(p_post uuid)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if not exists(select 1 from public.content_posts where id=p_post and status='published')
  then raise exception 'post not available'; end if;

  delete from public.content_saves where user_id=auth.uid() and post_id=p_post;
  if found then return false; end if;

  insert into public.content_saves(user_id,post_id) values(auth.uid(),p_post);
  return true;
end $$;

create or replace function public.public_content_feed(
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
  published_at timestamptz
)
language sql
stable
security definer
set search_path=public
as $$
  select p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
         p.related_market_post_id,p.related_job_id,p.published_at
  from public.content_posts p
  where p.status='published'
    and (p_kind is null or p_kind='' or p.content_kind=p_kind)
    and (
      p_query is null or trim(p_query)=''
      or p.title ilike '%'||trim(p_query)||'%'
      or p.body ilike '%'||trim(p_query)||'%'
      or p.author_name ilike '%'||trim(p_query)||'%'
    )
  order by p.published_at desc
  limit least(greatest(coalesce(p_limit,40),1),100)
$$;

revoke execute on function public.create_content_post(text,text,text,uuid,uuid) from public,anon;
grant execute on function public.create_content_post(text,text,text,uuid,uuid) to authenticated;

revoke execute on function public.withdraw_content_post(uuid),public.toggle_content_save(uuid) from public,anon;
grant execute on function public.withdraw_content_post(uuid),public.toggle_content_save(uuid) to authenticated;

revoke execute on function public.public_content_feed(integer,text,text) from public;
grant execute on function public.public_content_feed(integer,text,text) to anon,authenticated;

commit;