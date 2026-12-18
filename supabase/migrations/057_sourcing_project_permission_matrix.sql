-- WEONDU Faz 1 — Sourcing Project bazlı yetki matrisi
-- Şirket genel rollerinden ayrı, proje özelinde görüntüleme / düzenleme / kısa liste / karar / erişim yönetimi.
begin;

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('trade.sourcing_create','Tedarik Projesi Oluştur','Yeni Sourcing Project / tedarik projesi oluşturabilir.','trade',45)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','trade.sourcing_create'),
  ('procurement','trade.sourcing_create')
on conflict do nothing;

create unique index if not exists sourcing_projects_id_company_unique
  on public.sourcing_projects(id,company_id);

create table if not exists public.sourcing_project_access(
  project_id uuid not null,
  company_id uuid not null,
  user_id uuid not null,
  can_view boolean not null default true,
  can_edit boolean not null default false,
  can_shortlist boolean not null default false,
  can_decide boolean not null default false,
  can_manage_access boolean not null default false,
  granted_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key(project_id,user_id),
  foreign key(project_id,company_id) references public.sourcing_projects(id,company_id) on delete cascade,
  foreign key(company_id,user_id) references public.company_members(company_id,user_id) on delete cascade,
  constraint sourcing_project_access_view_guard check(
    can_view or (not can_edit and not can_shortlist and not can_decide and not can_manage_access)
  )
);

create index if not exists sourcing_project_access_company_user_idx
  on public.sourcing_project_access(company_id,user_id,project_id);

alter table public.sourcing_project_access enable row level security;
revoke all on public.sourcing_project_access from anon,authenticated;

-- Existing projects remain usable: creator is the explicit project owner.
insert into public.sourcing_project_access(
  project_id,company_id,user_id,can_view,can_edit,can_shortlist,can_decide,can_manage_access,granted_by
)
select id,company_id,created_by,true,true,true,true,true,created_by
from public.sourcing_projects
on conflict(project_id,user_id) do update set
  can_view=true,can_edit=true,can_shortlist=true,can_decide=true,can_manage_access=true,
  updated_at=clock_timestamp();

create or replace function public.sourcing_project_user_has_permission(
  p_project uuid,p_user uuid,p_permission text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare
  pr public.sourcing_projects;
  a public.sourcing_project_access;
begin
  if p_project is null or p_user is null
     or p_permission not in ('view','edit','shortlist','decision','manage_access')
  then return false; end if;

  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null then return false; end if;

  if not exists(
    select 1 from public.profiles p
    where p.id=p_user and p.is_active
  ) then return false; end if;

  if not exists(
    select 1 from public.company_members cm
    where cm.company_id=pr.company_id and cm.user_id=p_user
  ) then return false; end if;

  -- Company base admins retain governance override; ordinary company permissions do not
  -- automatically grant access to a specific sourcing project.
  if (p_user=auth.uid() and public.is_admin())
     or public.company_member_is_base_admin(pr.company_id,p_user)
     or pr.created_by=p_user
  then return true; end if;

  select * into a
  from public.sourcing_project_access
  where project_id=p_project and user_id=p_user;

  if a.project_id is null then return false; end if;

  return case p_permission
    when 'view' then a.can_view
    when 'edit' then a.can_edit
    when 'shortlist' then a.can_shortlist
    when 'decision' then a.can_decide
    when 'manage_access' then a.can_manage_access
    else false
  end;
end $$;

create or replace function public.sourcing_project_has_permission(
  p_project uuid,p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.sourcing_project_user_has_permission(p_project,auth.uid(),p_permission)
$$;

drop policy if exists sourcing_projects_read on public.sourcing_projects;
create policy sourcing_projects_read on public.sourcing_projects
for select to authenticated using(
  public.is_active_user()
  and public.sourcing_project_user_has_permission(id,auth.uid(),'view')
);

drop policy if exists sourcing_shortlist_read on public.sourcing_shortlist;
create policy sourcing_shortlist_read on public.sourcing_shortlist
for select to authenticated using(
  public.is_active_user()
  and public.sourcing_project_user_has_permission(project_id,auth.uid(),'view')
);

create or replace function public.sourcing_project_my_permissions(p_project uuid)
returns table(
  can_view boolean,
  can_edit boolean,
  can_shortlist boolean,
  can_decide boolean,
  can_manage_access boolean,
  is_creator boolean,
  is_company_admin boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare pr public.sourcing_projects;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or pr.company_id<>public.current_company_id() then
    return query select false,false,false,false,false,false,false;
    return;
  end if;

  return query select
    public.sourcing_project_user_has_permission(pr.id,auth.uid(),'view'),
    public.sourcing_project_user_has_permission(pr.id,auth.uid(),'edit'),
    public.sourcing_project_user_has_permission(pr.id,auth.uid(),'shortlist'),
    public.sourcing_project_user_has_permission(pr.id,auth.uid(),'decision'),
    public.sourcing_project_user_has_permission(pr.id,auth.uid(),'manage_access'),
    pr.created_by=auth.uid(),
    public.company_member_is_base_admin(pr.company_id,auth.uid());
end $$;

create or replace function public.my_sourcing_projects()
returns table(
  id uuid,
  company_id uuid,
  created_by uuid,
  source_post_id uuid,
  name text,
  target_kind text,
  query_text text,
  category text,
  city text,
  notes text,
  status text,
  created_at timestamptz,
  updated_at timestamptz,
  can_edit boolean,
  can_shortlist boolean,
  can_decide boolean,
  can_manage_access boolean
)
language sql stable security definer
set search_path=public
as $$
  select
    p.id,p.company_id,p.created_by,p.source_post_id,p.name,p.target_kind,p.query_text,
    p.category,p.city,p.notes,p.status,p.created_at,p.updated_at,
    public.sourcing_project_user_has_permission(p.id,auth.uid(),'edit'),
    public.sourcing_project_user_has_permission(p.id,auth.uid(),'shortlist'),
    public.sourcing_project_user_has_permission(p.id,auth.uid(),'decision'),
    public.sourcing_project_user_has_permission(p.id,auth.uid(),'manage_access')
  from public.sourcing_projects p
  where p.company_id=public.current_company_id()
    and public.sourcing_project_user_has_permission(p.id,auth.uid(),'view')
  order by p.created_at desc
$$;

create or replace function public.sourcing_project_team_access(p_project uuid)
returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text,
  function_roles text[],
  can_view boolean,
  can_edit boolean,
  can_shortlist boolean,
  can_decide boolean,
  can_manage_access boolean,
  is_creator boolean,
  is_company_admin boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare pr public.sourcing_projects;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null
     or pr.company_id<>public.current_company_id()
     or not public.sourcing_project_user_has_permission(p_project,auth.uid(),'manage_access')
  then raise exception 'project access management permission required'; end if;

  return query
  select
    cm.user_id,
    coalesce(p.full_name,''),
    coalesce(p.job_title,''),
    cm.member_role,
    coalesce(array(
      select mr.role_code
      from public.company_member_function_roles mr
      join public.company_function_roles fr on fr.code=mr.role_code
      where mr.company_id=cm.company_id and mr.user_id=cm.user_id
      order by fr.sort_order
    ),'{}'::text[]),
    public.sourcing_project_user_has_permission(pr.id,cm.user_id,'view'),
    public.sourcing_project_user_has_permission(pr.id,cm.user_id,'edit'),
    public.sourcing_project_user_has_permission(pr.id,cm.user_id,'shortlist'),
    public.sourcing_project_user_has_permission(pr.id,cm.user_id,'decision'),
    public.sourcing_project_user_has_permission(pr.id,cm.user_id,'manage_access'),
    pr.created_by=cm.user_id,
    public.company_member_is_base_admin(pr.company_id,cm.user_id)
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  where cm.company_id=pr.company_id
  order by
    case when pr.created_by=cm.user_id then 0
         when cm.member_role in ('company_admin','provider_admin') then 1
         else 2 end,
    coalesce(p.full_name,'');
end $$;

create or replace function public.set_sourcing_project_member_access(
  p_project uuid,p_user uuid,p_can_view boolean,p_can_edit boolean,
  p_can_shortlist boolean,p_can_decide boolean,p_can_manage_access boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  pr public.sourcing_projects;
  effective_view boolean;
begin
  select * into pr from public.sourcing_projects where id=p_project for update;
  if pr.id is null
     or pr.company_id<>public.current_company_id()
     or not public.sourcing_project_user_has_permission(p_project,auth.uid(),'manage_access')
  then raise exception 'project access management permission required'; end if;

  if p_user=pr.created_by then raise exception 'project creator access is immutable'; end if;
  if not exists(
    select 1 from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=pr.company_id and cm.user_id=p_user
  ) then raise exception 'target user is not an active company member'; end if;

  effective_view:=coalesce(p_can_view,false)
    or coalesce(p_can_edit,false)
    or coalesce(p_can_shortlist,false)
    or coalesce(p_can_decide,false)
    or coalesce(p_can_manage_access,false);

  if not effective_view then
    delete from public.sourcing_project_access
    where project_id=p_project and user_id=p_user;
  else
    insert into public.sourcing_project_access(
      project_id,company_id,user_id,can_view,can_edit,can_shortlist,can_decide,can_manage_access,
      granted_by,updated_at
    ) values(
      p_project,pr.company_id,p_user,true,coalesce(p_can_edit,false),coalesce(p_can_shortlist,false),
      coalesce(p_can_decide,false),coalesce(p_can_manage_access,false),auth.uid(),clock_timestamp()
    )
    on conflict(project_id,user_id) do update set
      can_view=true,
      can_edit=excluded.can_edit,
      can_shortlist=excluded.can_shortlist,
      can_decide=excluded.can_decide,
      can_manage_access=excluded.can_manage_access,
      granted_by=auth.uid(),
      updated_at=clock_timestamp();
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'sourcing_project_access_updated','sourcing_project',p_project,
    jsonb_build_object(
      'target_user_id',p_user,'can_view',effective_view,'can_edit',coalesce(p_can_edit,false),
      'can_shortlist',coalesce(p_can_shortlist,false),'can_decide',coalesce(p_can_decide,false),
      'can_manage_access',coalesce(p_can_manage_access,false)
    )
  );
end $$;

create or replace function public.create_sourcing_project(
  p_name text,p_source_post uuid,p_target_kind text,p_query text,p_category text,p_city text,p_notes text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; src public.market_posts; v uuid; target text; q text; cat text; loc text;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  if not public.current_company_has_permission('trade.sourcing_create')
  then raise exception 'trade.sourcing_create permission required'; end if;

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

  insert into public.sourcing_projects(
    company_id,created_by,source_post_id,name,target_kind,query_text,category,city,notes
  ) values(
    c,auth.uid(),p_source_post,trim(p_name),target,q,cat,loc,nullif(trim(coalesce(p_notes,'')),'')
  ) returning id into v;

  insert into public.sourcing_project_access(
    project_id,company_id,user_id,can_view,can_edit,can_shortlist,can_decide,can_manage_access,granted_by
  ) values(v,c,auth.uid(),true,true,true,true,true,auth.uid())
  on conflict(project_id,user_id) do nothing;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_project_created','sourcing_project',v,
    jsonb_build_object('target_kind',target,'source_post_id',p_source_post,'project_access','owner'));

  return v;
end $$;

create or replace function public.update_sourcing_project(
  p_project uuid,p_name text,p_query text,p_category text,p_city text,p_notes text
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.sourcing_project_user_has_permission(p_project,auth.uid(),'edit')
  then raise exception 'project edit permission required'; end if;

  if p_name is null or char_length(trim(p_name)) not between 2 and 180
     or char_length(coalesce(p_query,''))>300
     or char_length(coalesce(p_category,''))>120
     or char_length(coalesce(p_city,''))>100
     or char_length(coalesce(p_notes,''))>4000
  then raise exception 'invalid sourcing project'; end if;

  update public.sourcing_projects set
    name=trim(p_name),
    query_text=nullif(trim(coalesce(p_query,'')),''),
    category=nullif(trim(coalesce(p_category,'')),''),
    city=nullif(trim(coalesce(p_city,'')),''),
    notes=nullif(trim(coalesce(p_notes,'')),''),
    updated_at=clock_timestamp()
  where id=p_project;

  if not found then raise exception 'project not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_project_updated','sourcing_project',p_project,'{}'::jsonb);
end $$;

create or replace function public.set_sourcing_project_status(p_project uuid,p_status text)
returns void
language plpgsql security definer set search_path=public
as $$
declare pr public.sourcing_projects;
begin
  if p_status not in ('active','paused','completed') then raise exception 'invalid status'; end if;

  select * into pr from public.sourcing_projects where id=p_project for update;
  if pr.id is null then raise exception 'project not found'; end if;

  if p_status='completed' or pr.status='completed' then
    if not public.sourcing_project_user_has_permission(p_project,auth.uid(),'decision')
    then raise exception 'project decision permission required'; end if;
  else
    if not public.sourcing_project_user_has_permission(p_project,auth.uid(),'edit')
    then raise exception 'project edit permission required'; end if;
  end if;

  update public.sourcing_projects
  set status=p_status,updated_at=clock_timestamp()
  where id=p_project;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_project_status_changed','sourcing_project',p_project,
    jsonb_build_object('status',p_status));
end $$;

create or replace function public.add_sourcing_shortlist(p_project uuid,p_candidate uuid,p_note text)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare pr public.sourcing_projects; candidate public.market_posts; v uuid;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null
     or pr.status='completed'
     or not public.sourcing_project_user_has_permission(p_project,auth.uid(),'shortlist')
  then raise exception 'project shortlist permission required'; end if;

  select * into candidate from public.market_posts where id=p_candidate and status='active';
  if candidate.id is null or candidate.company_id=pr.company_id or candidate.kind<>pr.target_kind
  then raise exception 'candidate not available'; end if;
  if char_length(coalesce(p_note,''))>2000 then raise exception 'note too long'; end if;

  insert into public.sourcing_shortlist(project_id,candidate_post_id,created_by,note)
  values(p_project,p_candidate,auth.uid(),nullif(trim(coalesce(p_note,'')),''))
  on conflict(project_id,candidate_post_id) do update
  set note=coalesce(excluded.note,public.sourcing_shortlist.note),updated_at=clock_timestamp()
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_shortlist_added','sourcing_project',p_project,
    jsonb_build_object('candidate_post_id',p_candidate));

  return v;
end $$;

create or replace function public.remove_sourcing_shortlist(p_shortlist uuid)
returns void
language plpgsql security definer set search_path=public
as $$
declare s public.sourcing_shortlist;
begin
  select * into s from public.sourcing_shortlist where id=p_shortlist;
  if s.id is null then raise exception 'shortlist item not found'; end if;

  if not public.sourcing_project_user_has_permission(s.project_id,auth.uid(),'shortlist')
     or (
       s.stage in ('selected','rejected')
       and not public.sourcing_project_user_has_permission(s.project_id,auth.uid(),'decision')
     )
  then raise exception 'project shortlist permission required'; end if;

  delete from public.sourcing_shortlist where id=p_shortlist;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_shortlist_removed','sourcing_project',s.project_id,
    jsonb_build_object('candidate_post_id',s.candidate_post_id,'stage',s.stage));
end $$;

create or replace function public.set_sourcing_shortlist_stage(p_shortlist uuid,p_stage text)
returns void
language plpgsql security definer set search_path=public
as $$
declare s public.sourcing_shortlist;
begin
  if p_stage not in ('saved','contacted','responded','selected','rejected')
  then raise exception 'invalid stage'; end if;

  select * into s from public.sourcing_shortlist where id=p_shortlist;
  if s.id is null then raise exception 'shortlist item not found'; end if;

  if p_stage in ('selected','rejected') or s.stage in ('selected','rejected') then
    if not public.sourcing_project_user_has_permission(s.project_id,auth.uid(),'decision')
    then raise exception 'project decision permission required'; end if;
  else
    if not public.sourcing_project_user_has_permission(s.project_id,auth.uid(),'shortlist')
    then raise exception 'project shortlist permission required'; end if;
  end if;

  update public.sourcing_shortlist
  set stage=p_stage,updated_at=clock_timestamp()
  where id=p_shortlist;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'sourcing_shortlist_stage_changed','sourcing_project',s.project_id,
    jsonb_build_object('shortlist_id',p_shortlist,'candidate_post_id',s.candidate_post_id,'stage',p_stage));
end $$;

-- Preserve SmartTag Lite matching while enforcing project-specific view access.
create or replace function public.sourcing_project_candidates(p_project uuid,p_limit integer default 50)
returns table(
  candidate_post_id uuid,kind text,category text,title text,description text,quantity numeric,unit text,
  city text,delivery_date date,offer_deadline date,published_at timestamptz,relevance_score integer
)
language plpgsql stable security definer set search_path=public
as $$
declare pr public.sourcing_projects; src_hs text; src_tags text[];
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.sourcing_project_user_has_permission(p_project,auth.uid(),'view')
  then raise exception 'project view permission required'; end if;

  if pr.source_post_id is not null then
    select hs_code,smart_tags into src_hs,src_tags from public.market_posts where id=pr.source_post_id;
  end if;

  return query
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
    least(100,(
      case when pr.category is not null and lower(p.category)=lower(pr.category) then 30
           when pr.category is not null and lower(p.category) like '%'||lower(pr.category)||'%' then 20 else 0 end
      + case when pr.city is not null and lower(p.city)=lower(pr.city) then 10 else 0 end
      + case when pr.query_text is not null and lower(concat_ws(' ',p.title,p.description,array_to_string(p.smart_tags,' '))) like '%'||lower(pr.query_text)||'%' then 20 else 0 end
      + case when src_hs is not null and p.hs_code=src_hs then 25
             when src_hs is not null and p.hs_code is not null
               and char_length(src_hs)>=6 and char_length(p.hs_code)>=6
               and left(src_hs,6)=left(p.hs_code,6) then 16
             else 0 end
      + least(24,4*coalesce((
          select count(*)::integer
          from unnest(coalesce(src_tags,'{}'::text[])) st
          where exists(
            select 1 from unnest(coalesce(p.smart_tags,'{}'::text[])) ct
            where lower(ct)=lower(st)
          )
        ),0))
      + case when exists(
          select 1 from public.company_category_verifications cv
          where cv.company_id=p.company_id and cv.status='verified'
            and (cv.expires_at is null or cv.expires_at>clock_timestamp())
            and (
              cv.category_key=lower(regexp_replace(trim(p.category),'\s+',' ','g'))
              or lower(p.category) like '%'||cv.category_key||'%'
              or cv.category_key like '%'||lower(p.category)||'%'
            )
        ) then 8 else 0 end
      + case when exists(
          select 1 from public.company_trade_signals ts
          where ts.company_id=p.company_id and ts.status='verified'
            and ts.direction in ('export','both')
            and (ts.expires_at is null or ts.expires_at>clock_timestamp())
            and (
              p.hs_code is null or ts.hs_code is null or ts.hs_code=p.hs_code
              or (char_length(ts.hs_code)>=6 and char_length(p.hs_code)>=6 and left(ts.hs_code,6)=left(p.hs_code,6))
            )
        ) then 8 else 0 end
    ))::integer as relevance_score
  from public.market_posts p
  where p.status='active' and p.company_id<>pr.company_id and p.kind=pr.target_kind
    and (
      pr.category is null
      or lower(p.category) like '%'||lower(pr.category)||'%'
      or exists(select 1 from unnest(p.smart_tags) t where lower(t) like '%'||lower(pr.category)||'%')
    )
    and (pr.city is null or lower(p.city)=lower(pr.city))
    and (
      pr.query_text is null
      or lower(p.title) like '%'||lower(pr.query_text)||'%'
      or lower(p.description) like '%'||lower(pr.query_text)||'%'
      or lower(p.category) like '%'||lower(pr.query_text)||'%'
      or exists(select 1 from unnest(p.smart_tags) t where lower(t) like '%'||lower(pr.query_text)||'%')
    )
  order by relevance_score desc,p.published_at desc
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;

revoke execute on function public.sourcing_project_user_has_permission(uuid,uuid,text) from public,anon,authenticated;

revoke execute on function public.sourcing_project_has_permission(uuid,text),
  public.sourcing_project_my_permissions(uuid),
  public.my_sourcing_projects(),
  public.sourcing_project_team_access(uuid),
  public.set_sourcing_project_member_access(uuid,uuid,boolean,boolean,boolean,boolean,boolean),
  public.update_sourcing_project(uuid,text,text,text,text,text),
  public.create_sourcing_project(text,uuid,text,text,text,text,text),
  public.set_sourcing_project_status(uuid,text),
  public.add_sourcing_shortlist(uuid,uuid,text),
  public.remove_sourcing_shortlist(uuid),
  public.set_sourcing_shortlist_stage(uuid,text),
  public.sourcing_project_candidates(uuid,integer)
from public,anon;

grant execute on function public.sourcing_project_has_permission(uuid,text),
  public.sourcing_project_my_permissions(uuid),
  public.my_sourcing_projects(),
  public.sourcing_project_team_access(uuid),
  public.set_sourcing_project_member_access(uuid,uuid,boolean,boolean,boolean,boolean,boolean),
  public.update_sourcing_project(uuid,text,text,text,text,text),
  public.create_sourcing_project(text,uuid,text,text,text,text,text),
  public.set_sourcing_project_status(uuid,text),
  public.add_sourcing_shortlist(uuid,uuid,text),
  public.remove_sourcing_shortlist(uuid),
  public.set_sourcing_shortlist_stage(uuid,text),
  public.sourcing_project_candidates(uuid,integer)
to authenticated;

commit;
