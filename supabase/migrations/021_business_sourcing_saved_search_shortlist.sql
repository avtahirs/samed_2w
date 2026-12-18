
begin;

create table public.saved_searches(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  created_by uuid not null references public.profiles(id),
  name text not null,
  query_text text,
  filter_type text not null default 'all',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint saved_search_name_len check(char_length(name) between 2 and 120),
  constraint saved_search_query_len check(query_text is null or char_length(query_text)<=300),
  constraint saved_search_filter_type check(filter_type in ('all','demand','supply','goods','services','servis','kirala','devir'))
);

create table public.sourcing_projects(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  created_by uuid not null references public.profiles(id),
  source_post_id uuid references public.market_posts(id) on delete set null,
  name text not null,
  target_kind text not null,
  query_text text,
  category text,
  city text,
  notes text,
  status text not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint sourcing_project_name_len check(char_length(name) between 2 and 180),
  constraint sourcing_target_kind check(target_kind in ('goods_supply','service_supply')),
  constraint sourcing_query_len check(query_text is null or char_length(query_text)<=300),
  constraint sourcing_category_len check(category is null or char_length(category)<=120),
  constraint sourcing_city_len check(city is null or char_length(city)<=100),
  constraint sourcing_notes_len check(notes is null or char_length(notes)<=4000),
  constraint sourcing_status check(status in ('active','paused','completed'))
);

create unique index sourcing_projects_source_unique
on public.sourcing_projects(company_id,source_post_id)
where source_post_id is not null;

create table public.sourcing_shortlist(
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.sourcing_projects(id) on delete cascade,
  candidate_post_id uuid not null references public.market_posts(id) on delete cascade,
  created_by uuid not null references public.profiles(id),
  stage text not null default 'saved',
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(project_id,candidate_post_id),
  constraint sourcing_shortlist_stage check(stage in ('saved','contacted','responded','selected','rejected')),
  constraint sourcing_shortlist_note_len check(note is null or char_length(note)<=2000)
);

create index saved_searches_company_created_idx on public.saved_searches(company_id,created_at desc);
create index sourcing_projects_company_status_idx on public.sourcing_projects(company_id,status,created_at desc);
create index sourcing_shortlist_project_stage_idx on public.sourcing_shortlist(project_id,stage,created_at desc);
create index sourcing_shortlist_candidate_idx on public.sourcing_shortlist(candidate_post_id);

alter table public.saved_searches enable row level security;
alter table public.sourcing_projects enable row level security;
alter table public.sourcing_shortlist enable row level security;

create policy saved_searches_read on public.saved_searches
for select to authenticated using(public.is_active_user() and public.is_company_member(company_id));

create policy sourcing_projects_read on public.sourcing_projects
for select to authenticated using(public.is_active_user() and public.is_company_member(company_id));

create policy sourcing_shortlist_read on public.sourcing_shortlist
for select to authenticated using(
  public.is_active_user() and exists(
    select 1 from public.sourcing_projects p
    where p.id=project_id and public.is_company_member(p.company_id)
  )
);

revoke all on public.saved_searches,public.sourcing_projects,public.sourcing_shortlist from anon,authenticated;
grant select on public.saved_searches,public.sourcing_projects,public.sourcing_shortlist to authenticated;

create or replace function public.create_saved_search(p_name text,p_query text,p_filter_type text)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; v uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;
  if p_name is null or char_length(trim(p_name)) not between 2 and 120
     or char_length(coalesce(p_query,''))>300
     or p_filter_type not in ('all','demand','supply','goods','services','servis','kirala','devir')
  then raise exception 'invalid saved search'; end if;

  insert into public.saved_searches(company_id,created_by,name,query_text,filter_type)
  values(c,auth.uid(),trim(p_name),nullif(trim(coalesce(p_query,'')),''),p_filter_type)
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'saved_search_created','saved_search',v,jsonb_build_object('filter_type',p_filter_type));
  return v;
end $$;

create or replace function public.set_saved_search_active(p_search uuid,p_active boolean)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  update public.saved_searches
  set is_active=p_active,updated_at=clock_timestamp()
  where id=p_search and public.is_company_member(company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.delete_saved_search(p_search uuid)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  delete from public.saved_searches
  where id=p_search and public.is_company_member(company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.create_sourcing_project(
  p_name text,p_source_post uuid,p_target_kind text,p_query text,p_category text,p_city text,p_notes text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; src public.market_posts; v uuid; target text; q text; cat text; loc text;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  target:=nullif(trim(coalesce(p_target_kind,'')),'');
  q:=nullif(trim(coalesce(p_query,'')),'');
  cat:=nullif(trim(coalesce(p_category,'')),'');
  loc:=nullif(trim(coalesce(p_city,'')),'');

  if p_source_post is not null then
    select * into src from public.market_posts where id=p_source_post and company_id=c;
    if src.id is null or src.kind not in ('goods_demand','service_demand') then
      raise exception 'source demand not available';
    end if;
    target:=case src.kind when 'goods_demand' then 'goods_supply' else 'service_supply' end;
    q:=coalesce(q,src.title);
    cat:=coalesce(cat,src.category);
    loc:=coalesce(loc,src.city);
  end if;

  if p_name is null or char_length(trim(p_name)) not between 2 and 180
     or target not in ('goods_supply','service_supply')
     or char_length(coalesce(q,''))>300
     or char_length(coalesce(cat,''))>120
     or char_length(coalesce(loc,''))>100
     or char_length(coalesce(p_notes,''))>4000
  then raise exception 'invalid sourcing project'; end if;

  insert into public.sourcing_projects(company_id,created_by,source_post_id,name,target_kind,query_text,category,city,notes)
  values(c,auth.uid(),p_source_post,trim(p_name),target,q,cat,loc,nullif(trim(coalesce(p_notes,'')),''))
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_project_created','sourcing_project',v,jsonb_build_object('target_kind',target,'source_post_id',p_source_post));
  return v;
end $$;

create or replace function public.sourcing_project_candidates(p_project uuid,p_limit integer default 50)
returns table(
  candidate_post_id uuid,kind text,category text,title text,description text,quantity numeric,unit text,
  city text,delivery_date date,offer_deadline date,published_at timestamptz,relevance_score integer
)
language plpgsql stable security definer set search_path=public
as $$
declare pr public.sourcing_projects;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.is_company_member(pr.company_id) then raise exception 'not authorized'; end if;

  return query
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
    (
      case when pr.category is not null and lower(p.category)=lower(pr.category) then 40
           when pr.category is not null and lower(p.category) like '%'||lower(pr.category)||'%' then 25 else 0 end
      + case when pr.city is not null and lower(p.city)=lower(pr.city) then 20 else 0 end
      + case when pr.query_text is not null and lower(p.title) like '%'||lower(pr.query_text)||'%' then 30 else 0 end
      + case when pr.query_text is not null and lower(p.description) like '%'||lower(pr.query_text)||'%' then 10 else 0 end
    )::integer as relevance_score
  from public.market_posts p
  where p.status='active'
    and p.company_id<>pr.company_id
    and p.kind=pr.target_kind
    and (pr.category is null or lower(p.category) like '%'||lower(pr.category)||'%')
    and (pr.city is null or lower(p.city)=lower(pr.city))
    and (
      pr.query_text is null
      or lower(p.title) like '%'||lower(pr.query_text)||'%'
      or lower(p.description) like '%'||lower(pr.query_text)||'%'
      or lower(p.category) like '%'||lower(pr.query_text)||'%'
    )
  order by relevance_score desc,p.published_at desc
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;

create or replace function public.add_sourcing_shortlist(p_project uuid,p_candidate uuid,p_note text)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare pr public.sourcing_projects; candidate public.market_posts; v uuid;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.is_company_member(pr.company_id) or pr.status='completed'
  then raise exception 'not authorized'; end if;
  select * into candidate from public.market_posts where id=p_candidate and status='active';
  if candidate.id is null or candidate.company_id=pr.company_id or candidate.kind<>pr.target_kind
  then raise exception 'candidate not available'; end if;
  if char_length(coalesce(p_note,''))>2000 then raise exception 'note too long'; end if;

  insert into public.sourcing_shortlist(project_id,candidate_post_id,created_by,note)
  values(p_project,p_candidate,auth.uid(),nullif(trim(coalesce(p_note,'')),''))
  on conflict(project_id,candidate_post_id) do update
  set note=coalesce(excluded.note,public.sourcing_shortlist.note),updated_at=clock_timestamp()
  returning id into v;

  return v;
end $$;

create or replace function public.remove_sourcing_shortlist(p_shortlist uuid)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  delete from public.sourcing_shortlist s
  using public.sourcing_projects p
  where s.id=p_shortlist and p.id=s.project_id and public.is_company_member(p.company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.set_sourcing_shortlist_stage(p_shortlist uuid,p_stage text)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if p_stage not in ('saved','contacted','responded','selected','rejected') then raise exception 'invalid stage'; end if;
  update public.sourcing_shortlist s
  set stage=p_stage,updated_at=clock_timestamp()
  from public.sourcing_projects p
  where s.id=p_shortlist and p.id=s.project_id and public.is_company_member(p.company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.set_sourcing_project_status(p_project uuid,p_status text)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if p_status not in ('active','paused','completed') then raise exception 'invalid status'; end if;
  update public.sourcing_projects
  set status=p_status,updated_at=clock_timestamp()
  where id=p_project and public.is_company_member(company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

revoke execute on function public.create_saved_search(text,text,text),
  public.set_saved_search_active(uuid,boolean),public.delete_saved_search(uuid),
  public.create_sourcing_project(text,uuid,text,text,text,text,text),
  public.sourcing_project_candidates(uuid,integer),
  public.add_sourcing_shortlist(uuid,uuid,text),public.remove_sourcing_shortlist(uuid),
  public.set_sourcing_shortlist_stage(uuid,text),public.set_sourcing_project_status(uuid,text)
from public,anon;

grant execute on function public.create_saved_search(text,text,text),
  public.set_saved_search_active(uuid,boolean),public.delete_saved_search(uuid),
  public.create_sourcing_project(text,uuid,text,text,text,text,text),
  public.sourcing_project_candidates(uuid,integer),
  public.add_sourcing_shortlist(uuid,uuid,text),public.remove_sourcing_shortlist(uuid),
  public.set_sourcing_shortlist_stage(uuid,text),public.set_sourcing_project_status(uuid,text)
to authenticated;

commit;
