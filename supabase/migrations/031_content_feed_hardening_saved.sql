begin;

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
    if not exists(select 1 from public.professional_profiles pp where pp.user_id=auth.uid())
    then raise exception 'professional profile required'; end if;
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

create or replace function public.saved_content_feed(p_limit integer default 100)
returns table(
  id uuid,
  author_kind text,
  author_name text,
  content_kind text,
  title text,
  body text,
  related_market_post_id uuid,
  related_job_id uuid,
  published_at timestamptz,
  saved_at timestamptz
)
language plpgsql
stable
security definer
set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;

  return query
  select p.id,p.author_kind,p.author_name,p.content_kind,p.title,p.body,
         p.related_market_post_id,p.related_job_id,p.published_at,s.created_at
  from public.content_saves s
  join public.content_posts p on p.id=s.post_id
  where s.user_id=auth.uid() and p.status='published'
  order by s.created_at desc
  limit least(greatest(coalesce(p_limit,100),1),100);
end $$;

revoke execute on function public.saved_content_feed(integer) from public,anon;
grant execute on function public.saved_content_feed(integer) to authenticated;

commit;