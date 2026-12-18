-- WEONDU Akış — sosyal etkileşim çekirdeğini depo migrasyonlarına sabitle
begin;

create table if not exists public.content_likes(
  user_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.content_posts(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(user_id,post_id)
);

create table if not exists public.content_comments(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.content_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check(char_length(body) between 1 and 1200),
  status text not null default 'visible' check(status in ('visible','deleted','hidden')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.content_sends(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.content_posts(id) on delete cascade,
  sender_user_id uuid not null references public.profiles(id) on delete cascade,
  recipient_user_id uuid references public.profiles(id) on delete cascade,
  recipient_company_id uuid references public.companies(id) on delete cascade,
  note text check(note is null or char_length(note)<=500),
  created_at timestamptz not null default now(),
  constraint content_sends_single_recipient check(num_nonnulls(recipient_user_id,recipient_company_id)=1)
);

create table if not exists public.content_share_events(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.content_posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  channel text not null check(channel in ('native','copy','whatsapp','email','other')),
  created_at timestamptz not null default now()
);

create table if not exists public.content_reports(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.content_posts(id) on delete cascade,
  reporter_user_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check(reason in ('spam','misleading','inappropriate','scam','rights','other')),
  details text check(details is null or char_length(details)<=1200),
  status text not null default 'open' check(status in ('open','reviewed','dismissed','actioned')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint content_reports_user_post_uq unique(reporter_user_id,post_id)
);

create index if not exists content_comments_post_created_idx on public.content_comments(post_id,created_at);
create index if not exists content_sends_post_idx on public.content_sends(post_id,created_at desc);
create index if not exists content_sends_user_idx on public.content_sends(recipient_user_id,created_at desc);
create index if not exists content_sends_company_idx on public.content_sends(recipient_company_id,created_at desc);
create index if not exists content_share_events_post_idx on public.content_share_events(post_id,created_at desc);
create index if not exists content_reports_status_created_idx on public.content_reports(status,created_at desc);

alter table public.content_likes enable row level security;
alter table public.content_comments enable row level security;
alter table public.content_sends enable row level security;
alter table public.content_share_events enable row level security;
alter table public.content_reports enable row level security;

revoke all on public.content_likes,public.content_comments,public.content_sends,public.content_share_events,public.content_reports
from anon,authenticated;

create or replace function public.toggle_content_like(p_post uuid)
returns boolean
language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if not exists(select 1 from public.content_posts where id=p_post and status='published')
  then raise exception 'post not available'; end if;

  delete from public.content_likes where user_id=auth.uid() and post_id=p_post;
  if found then return false; end if;

  insert into public.content_likes(user_id,post_id) values(auth.uid(),p_post);
  return true;
end
$$;

create or replace function public.public_content_engagement(p_posts uuid[])
returns table(
  post_id uuid,
  like_count bigint,
  comment_count bigint,
  share_count bigint,
  liked_by_me boolean
)
language sql stable security definer set search_path=public
as $$
  select
    p.id,
    (select count(*) from public.content_likes l where l.post_id=p.id),
    (select count(*) from public.content_comments c where c.post_id=p.id and c.status='visible'),
    (
      (select count(*) from public.content_sends s where s.post_id=p.id)
      +
      (select count(*) from public.content_share_events e where e.post_id=p.id)
    ),
    exists(
      select 1 from public.content_likes l
      where l.post_id=p.id and l.user_id=auth.uid()
    )
  from public.content_posts p
  where p.status='published'
    and p.id=any(coalesce(p_posts,'{}'::uuid[]))
$$;

create or replace function public.public_content_comments(
  p_post uuid,
  p_limit integer default 100
) returns table(
  id uuid,
  user_id uuid,
  author_name text,
  body text,
  created_at timestamptz,
  updated_at timestamptz,
  can_manage boolean
)
language sql stable security definer set search_path=public
as $$
  select
    c.id,
    c.user_id,
    coalesce(nullif(trim(p.full_name),''),'WEONDU kullanıcısı'),
    c.body,
    c.created_at,
    c.updated_at,
    (
      auth.uid() is not null
      and (auth.uid()=c.user_id or public.is_admin())
    )
  from public.content_comments c
  join public.profiles p on p.id=c.user_id
  join public.content_posts cp on cp.id=c.post_id and cp.status='published'
  where c.post_id=p_post and c.status='visible'
  order by c.created_at asc
  limit least(greatest(coalesce(p_limit,100),1),200)
$$;

create or replace function public.create_content_comment(p_post uuid,p_body text)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v_id uuid;
  v_author uuid;
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 1200
  then raise exception 'invalid comment'; end if;

  select author_user_id into v_author
  from public.content_posts
  where id=p_post and status='published';

  if v_author is null then raise exception 'post not available'; end if;

  insert into public.content_comments(post_id,user_id,body)
  values(p_post,auth.uid(),trim(p_body))
  returning id into v_id;

  if v_author<>auth.uid() then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      v_author,'content_comment','Gönderinize yorum yapıldı',left(trim(p_body),180),'content_post',p_post
    );
  end if;

  return v_id;
end
$$;

create or replace function public.update_content_comment(p_comment uuid,p_body text)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 1200
  then raise exception 'invalid comment'; end if;

  update public.content_comments
  set body=trim(p_body),updated_at=clock_timestamp()
  where id=p_comment and user_id=auth.uid() and status='visible';

  if not found then raise exception 'comment not available'; end if;
end
$$;

create or replace function public.delete_content_comment(p_comment uuid)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;

  update public.content_comments
  set status='deleted',body='[silindi]',updated_at=clock_timestamp()
  where id=p_comment
    and status='visible'
    and (user_id=auth.uid() or public.is_admin());

  if not found then raise exception 'comment not available'; end if;
end
$$;

create or replace function public.content_share_recipients()
returns table(target_key text,display_name text,subtitle text)
language sql stable security definer set search_path=public
as $$
  select x.target_key,x.display_name,x.subtitle
  from (
    select
      'company:'||c.id::text as target_key,
      c.name::text as display_name,
      concat_ws(' · ',nullif(c.sector,''),nullif(c.city,''))::text as subtitle,
      1 as sort_group
    from public.companies c
    where c.is_active and not public.is_company_member(c.id)

    union all

    select
      'user:'||p.id::text,
      p.full_name::text,
      coalesce(nullif(p.job_title,''),'Profesyonel')::text,
      2
    from public.profiles p
    where p.is_active
      and p.role<>'admin'
      and p.id<>auth.uid()
      and nullif(trim(p.full_name),'') is not null
  ) x
  where public.is_active_user()
  order by x.sort_group,x.display_name
  limit 80
$$;

create or replace function public.send_content_post(p_post uuid,p_target text,p_note text default null)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v_kind text;
  v_target uuid;
  v_id uuid;
  v_title text;
  v_sender text;
  r record;
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;

  select title into v_title
  from public.content_posts
  where id=p_post and status='published';

  if v_title is null then raise exception 'post not available'; end if;
  if p_note is not null and char_length(trim(p_note))>500
  then raise exception 'invalid note'; end if;

  v_kind:=split_part(coalesce(p_target,''),':',1);

  begin
    v_target:=nullif(split_part(coalesce(p_target,''),':',2),'')::uuid;
  exception when others then
    raise exception 'invalid recipient';
  end;

  if v_target is null then raise exception 'invalid recipient'; end if;

  select coalesce(nullif(trim(full_name),''),'WEONDU kullanıcısı')
  into v_sender
  from public.profiles
  where id=auth.uid();

  if v_kind='user' then
    if v_target=auth.uid()
       or not exists(
         select 1 from public.profiles
         where id=v_target and is_active and role<>'admin'
       )
    then raise exception 'invalid recipient'; end if;

    insert into public.content_sends(post_id,sender_user_id,recipient_user_id,note)
    values(p_post,auth.uid(),v_target,nullif(trim(coalesce(p_note,'')),''))
    returning id into v_id;

    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      v_target,'content_shared','Sizinle bir Akış gönderisi paylaşıldı',
      left(v_sender||' · '||v_title,500),'content_post',p_post
    );

  elsif v_kind='company' then
    if not exists(select 1 from public.companies where id=v_target and is_active)
       or public.is_company_member(v_target)
    then raise exception 'invalid recipient'; end if;

    insert into public.content_sends(post_id,sender_user_id,recipient_company_id,note)
    values(p_post,auth.uid(),v_target,nullif(trim(coalesce(p_note,'')),''))
    returning id into v_id;

    for r in
      select distinct cm.user_id
      from public.company_members cm
      join public.profiles p on p.id=cm.user_id and p.is_active
      where cm.company_id=v_target
    loop
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      values(
        r.user_id,'content_shared','Şirketinizle bir Akış gönderisi paylaşıldı',
        left(v_sender||' · '||v_title,500),'content_post',p_post
      );
    end loop;

  else
    raise exception 'invalid recipient';
  end if;

  return v_id;
end
$$;

create or replace function public.record_content_share(p_post uuid,p_channel text default 'other')
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if p_channel not in ('native','copy','whatsapp','email','other')
  then raise exception 'invalid share channel'; end if;
  if not exists(select 1 from public.content_posts where id=p_post and status='published')
  then raise exception 'post not available'; end if;

  insert into public.content_share_events(post_id,user_id,channel)
  values(p_post,auth.uid(),p_channel);
end
$$;

create or replace function public.report_content_post(
  p_post uuid,p_reason text,p_details text default null
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v_id uuid;
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;
  if p_reason not in ('spam','misleading','inappropriate','scam','rights','other')
  then raise exception 'invalid report reason'; end if;
  if p_details is not null and char_length(trim(p_details))>1200
  then raise exception 'invalid report details'; end if;
  if not exists(select 1 from public.content_posts where id=p_post and status='published')
  then raise exception 'post not available'; end if;

  insert into public.content_reports(post_id,reporter_user_id,reason,details)
  values(p_post,auth.uid(),p_reason,nullif(trim(coalesce(p_details,'')),''))
  on conflict(reporter_user_id,post_id) do update
    set reason=excluded.reason,
        details=excluded.details,
        status='open',
        updated_at=clock_timestamp()
  returning id into v_id;

  return v_id;
end
$$;

revoke execute on function public.toggle_content_like(uuid) from public,anon;
revoke execute on function public.create_content_comment(uuid,text) from public,anon;
revoke execute on function public.update_content_comment(uuid,text) from public,anon;
revoke execute on function public.delete_content_comment(uuid) from public,anon;
revoke execute on function public.content_share_recipients() from public,anon;
revoke execute on function public.send_content_post(uuid,text,text) from public,anon;
revoke execute on function public.record_content_share(uuid,text) from public,anon;
revoke execute on function public.report_content_post(uuid,text,text) from public,anon;
revoke execute on function public.public_content_engagement(uuid[]) from public;
revoke execute on function public.public_content_comments(uuid,integer) from public;

grant execute on function public.toggle_content_like(uuid) to authenticated;
grant execute on function public.create_content_comment(uuid,text) to authenticated;
grant execute on function public.update_content_comment(uuid,text) to authenticated;
grant execute on function public.delete_content_comment(uuid) to authenticated;
grant execute on function public.content_share_recipients() to authenticated;
grant execute on function public.send_content_post(uuid,text,text) to authenticated;
grant execute on function public.record_content_share(uuid,text) to authenticated;
grant execute on function public.report_content_post(uuid,text,text) to authenticated;
grant execute on function public.public_content_engagement(uuid[]) to anon,authenticated;
grant execute on function public.public_content_comments(uuid,integer) to anon,authenticated;

commit;
