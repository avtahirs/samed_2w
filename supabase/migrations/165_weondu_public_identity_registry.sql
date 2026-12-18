begin;

create table if not exists public.weondu_identity_registry(
  id uuid primary key default gen_random_uuid(),
  weondu_id text not null unique,
  entity_type text not null check(entity_type in ('user','company','reserved')),
  user_id uuid references public.profiles(id) on delete set null,
  company_id uuid references public.companies(id) on delete set null,
  display_label text not null,
  handle text,
  assigned_by uuid references public.profiles(id) on delete set null,
  assignment_kind text not null default 'automatic'
    check(assignment_kind in ('automatic','founder_reserved','system_reserved')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(weondu_id ~ '^[KC][0-9]{8}$'),
  check(substring(weondu_id from 2)::integer between 1 and 99999999),
  check(
    (entity_type='user' and user_id is not null and company_id is null)
    or (entity_type='company' and company_id is not null and user_id is null)
    or (entity_type='reserved' and user_id is null and company_id is null)
  )
);

create unique index if not exists weondu_identity_user_unique
  on public.weondu_identity_registry(user_id) where user_id is not null;
create unique index if not exists weondu_identity_company_unique
  on public.weondu_identity_registry(company_id) where company_id is not null;
create unique index if not exists weondu_identity_handle_unique
  on public.weondu_identity_registry(lower(handle)) where handle is not null;
create index if not exists weondu_identity_lookup_idx
  on public.weondu_identity_registry(weondu_id,lower(handle));

create table if not exists public.weondu_retired_ids(
  weondu_id text primary key check(weondu_id ~ '^[KC][0-9]{8}$'),
  retired_reason text not null,
  replaced_by text,
  retired_at timestamptz not null default now()
);

alter table public.weondu_identity_registry enable row level security;
alter table public.weondu_retired_ids enable row level security;
revoke all on public.weondu_identity_registry,public.weondu_retired_ids from public,anon,authenticated;

create or replace function public.normalize_weondu_handle(p_value text)
returns text
language plpgsql immutable set search_path=public
as $function$
declare v text;
begin
  v:=trim(coalesce(p_value,''));
  v:=regexp_replace(v,'^[Ww]:','','');
  v:=translate(lower(v),'çğıöşüâîû','cgiosuaiu');
  v:=regexp_replace(v,'[^a-z0-9._-]+','','g');
  v:=regexp_replace(v,'[._-]{2,}','-','g');
  v:=trim(both '.-_' from v);
  return left(v,30);
end
$function$;

create or replace function public.allocate_weondu_id(p_prefix text)
returns text
language plpgsql security definer set search_path=public
as $function$
declare
  v_prefix text:=upper(trim(coalesce(p_prefix,'')));
  v_num integer;
  v_id text;
  i integer;
begin
  if v_prefix not in ('K','C') then raise exception 'invalid WEONDU ID prefix'; end if;
  for i in 1..100 loop
    v_num:=100+floor(random()*99999900)::integer;
    v_id:=v_prefix||lpad(v_num::text,8,'0');
    if not exists(select 1 from public.weondu_identity_registry r where r.weondu_id=v_id)
       and not exists(select 1 from public.weondu_retired_ids x where x.weondu_id=v_id)
    then return v_id; end if;
  end loop;
  raise exception 'WEONDU ID allocation failed';
end
$function$;

create or replace function public.allocate_weondu_handle(p_label text)
returns text
language plpgsql security definer set search_path=public
as $function$
declare
  v_base text:=public.normalize_weondu_handle(p_label);
  v_candidate text;
  i integer;
begin
  if char_length(v_base)<3 then v_base:='weondu'; end if;
  v_base:=left(v_base,30);
  v_candidate:=v_base;
  if not exists(select 1 from public.weondu_identity_registry r where lower(r.handle)=lower(v_candidate))
  then return v_candidate; end if;
  for i in 1..100 loop
    v_candidate:=left(v_base,25)||'-'||lpad(floor(random()*10000)::integer::text,4,'0');
    if not exists(select 1 from public.weondu_identity_registry r where lower(r.handle)=lower(v_candidate))
    then return v_candidate; end if;
  end loop;
  raise exception 'WEONDU short name allocation failed';
end
$function$;

create or replace function public.ensure_weondu_identity(p_entity_type text,p_entity uuid,p_label text)
returns text
language plpgsql security definer set search_path=public
as $function$
declare v_existing text; v_id text; v_handle text;
begin
  if p_entity_type='user' then
    select r.weondu_id into v_existing from public.weondu_identity_registry r where r.user_id=p_entity;
    if v_existing is not null then return v_existing; end if;
    if not exists(select 1 from public.profiles p where p.id=p_entity) then raise exception 'user not found'; end if;
    v_id:=public.allocate_weondu_id('K');
    v_handle:=public.allocate_weondu_handle(p_label);
    insert into public.weondu_identity_registry(weondu_id,entity_type,user_id,display_label,handle)
    values(v_id,'user',p_entity,left(coalesce(nullif(trim(p_label),''),'WEONDU kullanıcısı'),200),v_handle);
    return v_id;
  elsif p_entity_type='company' then
    select r.weondu_id into v_existing from public.weondu_identity_registry r where r.company_id=p_entity;
    if v_existing is not null then return v_existing; end if;
    if not exists(select 1 from public.companies c where c.id=p_entity) then raise exception 'company not found'; end if;
    v_id:=public.allocate_weondu_id('C');
    v_handle:=public.allocate_weondu_handle(p_label);
    insert into public.weondu_identity_registry(weondu_id,entity_type,company_id,display_label,handle)
    values(v_id,'company',p_entity,left(coalesce(nullif(trim(p_label),''),'WEONDU kurumu'),200),v_handle);
    return v_id;
  end if;
  raise exception 'invalid identity entity type';
end
$function$;

create or replace function public.weondu_profile_identity_trigger()
returns trigger language plpgsql security definer set search_path=public
as $function$
begin
  perform public.ensure_weondu_identity('user',new.id,coalesce(new.full_name,'WEONDU kullanıcısı'));
  return new;
end
$function$;

create or replace function public.weondu_company_identity_trigger()
returns trigger language plpgsql security definer set search_path=public
as $function$
begin
  perform public.ensure_weondu_identity('company',new.id,new.name);
  return new;
end
$function$;

drop trigger if exists trg_weondu_profile_identity on public.profiles;
create trigger trg_weondu_profile_identity after insert on public.profiles
for each row execute function public.weondu_profile_identity_trigger();

drop trigger if exists trg_weondu_company_identity on public.companies;
create trigger trg_weondu_company_identity after insert on public.companies
for each row execute function public.weondu_company_identity_trigger();

insert into public.weondu_identity_registry(
  weondu_id,entity_type,user_id,display_label,handle,assignment_kind
)
select 'K00000001','user',o.user_id,coalesce(p.full_name,'Platform Kurucusu'),'tahirsonmez','founder_reserved'
from public.platform_owners o
join public.profiles p on p.id=o.user_id
where o.active
order by o.created_at
limit 1
on conflict(weondu_id) do nothing;

insert into public.weondu_identity_registry(
  weondu_id,entity_type,company_id,display_label,handle,assignment_kind
)
select 'K00000002','company',c.id,c.name,'kopru','founder_reserved'
from public.companies c
where lower(c.name) like 'köprü%'
order by c.created_at
limit 1
on conflict(weondu_id) do nothing;

insert into public.weondu_identity_registry(
  weondu_id,entity_type,display_label,handle,assignment_kind
)
values('K00000003','reserved','WEONDU','weondu','system_reserved')
on conflict(weondu_id) do nothing;

do $block$
declare r record;
begin
  for r in select p.id,p.full_name from public.profiles p
    where not exists(select 1 from public.weondu_identity_registry w where w.user_id=p.id)
  loop
    perform public.ensure_weondu_identity('user',r.id,coalesce(r.full_name,'WEONDU kullanıcısı'));
  end loop;
  for r in select c.id,c.name from public.companies c
    where not exists(select 1 from public.weondu_identity_registry w where w.company_id=c.id)
  loop
    perform public.ensure_weondu_identity('company',r.id,r.name);
  end loop;
end
$block$;

create or replace function public.public_weondu_identity(p_target_type text,p_target uuid)
returns table(weondu_id text,weondu_handle text,display_label text)
language sql stable security definer set search_path=public
as $function$
  select r.weondu_id,
         case when r.handle is null then null else 'W:'||lower(r.handle) end,
         r.display_label
  from public.weondu_identity_registry r
  where
    (p_target_type='user' and r.entity_type='user' and r.user_id=p_target
      and exists(select 1 from public.profiles p where p.id=p_target and p.is_active))
    or
    (p_target_type='company' and r.entity_type='company' and r.company_id=p_target
      and exists(select 1 from public.companies c where c.id=p_target and c.is_active))
  limit 1
$function$;

create or replace function public.my_weondu_identity()
returns table(weondu_id text,weondu_handle text,display_label text)
language sql stable security definer set search_path=public
as $function$
  select * from public.public_weondu_identity('user',auth.uid())
$function$;

create or replace function public.current_company_weondu_identity()
returns table(weondu_id text,weondu_handle text,display_label text)
language plpgsql stable security definer set search_path=public
as $function$
declare v_company uuid:=public.current_company_id();
begin
  if v_company is null then return; end if;
  return query select * from public.public_weondu_identity('company',v_company);
end
$function$;

create or replace function public.resolve_weondu_identity(p_query text)
returns table(entity_type text,entity_id uuid,weondu_id text,weondu_handle text,display_label text)
language plpgsql stable security definer set search_path=public
as $function$
declare v_raw text:=trim(coalesce(p_query,'')); v_id text; v_handle text;
begin
  if v_raw ~* '^[KC][0-9]{8}$' then
    v_id:=upper(v_raw);
    return query
    select r.entity_type,coalesce(r.user_id,r.company_id),r.weondu_id,
           case when r.handle is null then null else 'W:'||lower(r.handle) end,r.display_label
    from public.weondu_identity_registry r
    where r.weondu_id=v_id and r.entity_type in ('user','company')
    limit 1;
    return;
  end if;
  v_handle:=public.normalize_weondu_handle(v_raw);
  if char_length(v_handle)<3 then return; end if;
  return query
  select r.entity_type,coalesce(r.user_id,r.company_id),r.weondu_id,
         'W:'||lower(r.handle),r.display_label
  from public.weondu_identity_registry r
  where lower(r.handle)=lower(v_handle) and r.entity_type in ('user','company')
  limit 1;
end
$function$;

create or replace function public.set_my_weondu_handle(p_handle text,p_company uuid default null)
returns text
language plpgsql security definer set search_path=public
as $function$
declare v_handle text:=public.normalize_weondu_handle(p_handle); v_company uuid;
begin
  if auth.uid() is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if char_length(v_handle) not between 3 and 30 or v_handle !~ '^[a-z0-9][a-z0-9._-]{2,29}$'
  then raise exception 'invalid WEONDU short name'; end if;

  if p_company is null then
    update public.weondu_identity_registry r set handle=v_handle,updated_at=clock_timestamp()
    where r.user_id=auth.uid();
    if not found then raise exception 'WEONDU identity not found'; end if;
  else
    v_company:=public.current_company_id();
    if v_company is null or v_company<>p_company then raise exception 'active company required'; end if;
    if not public.current_company_has_permission('company.settings_manage')
       and not public.company_member_is_base_admin(v_company,auth.uid())
    then raise exception 'company settings permission required'; end if;
    update public.weondu_identity_registry r set handle=v_handle,updated_at=clock_timestamp()
    where r.company_id=v_company;
    if not found then raise exception 'WEONDU identity not found'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'weondu_handle_changed',
         case when p_company is null then 'profile' else 'company' end,
         coalesce(p_company,auth.uid()),jsonb_build_object('weondu_handle','W:'||v_handle));
  return 'W:'||v_handle;
exception when unique_violation then
  raise exception 'WEONDU short name is already in use';
end
$function$;

create or replace function public.owner_assign_reserved_weondu_id(
  p_weondu_id text,p_target_type text,p_target uuid default null,p_label text default null,p_handle text default null
) returns void
language plpgsql security definer set search_path=public
as $function$
declare
  v_id text:=upper(trim(coalesce(p_weondu_id,'')));
  v_num integer;
  v_existing public.weondu_identity_registry;
  v_reserved public.weondu_identity_registry;
  v_label text;
  v_handle text;
begin
  if not public.platform_owner() then raise exception 'platform owner access required'; end if;
  if v_id !~ '^[KC][0-9]{8}$' then raise exception 'invalid reserved WEONDU ID'; end if;
  v_num:=substring(v_id from 2)::integer;
  if v_num not between 1 and 99 then raise exception 'only the first 99 IDs are founder-reserved'; end if;
  if p_target_type not in ('user','company','reserved') then raise exception 'invalid target type'; end if;
  if left(v_id,1)='C' and p_target_type='user' then raise exception 'C IDs are for companies and institutions'; end if;

  select * into v_reserved from public.weondu_identity_registry r where r.weondu_id=v_id for update;
  if v_reserved.id is not null and v_reserved.entity_type<>'reserved' then
    if not ((p_target_type='user' and v_reserved.user_id=p_target)
         or (p_target_type='company' and v_reserved.company_id=p_target))
    then raise exception 'reserved WEONDU ID is already assigned'; end if;
    return;
  end if;

  if p_target_type='reserved' then
    if p_target is not null then raise exception 'reserved slot cannot have target'; end if;
    v_label:=left(coalesce(nullif(trim(p_label),''),v_id),200);
    v_handle:=case when nullif(trim(coalesce(p_handle,'')),'') is null then null
                   else public.normalize_weondu_handle(p_handle) end;
    if v_handle is not null and char_length(v_handle)<3 then raise exception 'invalid WEONDU short name'; end if;
    if v_reserved.id is null then
      insert into public.weondu_identity_registry(weondu_id,entity_type,display_label,handle,assigned_by,assignment_kind)
      values(v_id,'reserved',v_label,v_handle,auth.uid(),'founder_reserved');
    else
      update public.weondu_identity_registry
      set display_label=v_label,handle=coalesce(v_handle,handle),assigned_by=auth.uid(),
          assignment_kind='founder_reserved',updated_at=clock_timestamp()
      where id=v_reserved.id;
    end if;
  else
    if p_target is null then raise exception 'target required'; end if;
    if p_target_type='user' and not exists(select 1 from public.profiles p where p.id=p_target)
    then raise exception 'user not found'; end if;
    if p_target_type='company' and not exists(select 1 from public.companies c where c.id=p_target)
    then raise exception 'company not found'; end if;

    if p_target_type='user' then
      select * into v_existing from public.weondu_identity_registry r where r.user_id=p_target for update;
      select coalesce(nullif(trim(p_label),''),(select full_name from public.profiles where id=p_target),'WEONDU kullanıcısı') into v_label;
    else
      select * into v_existing from public.weondu_identity_registry r where r.company_id=p_target for update;
      select coalesce(nullif(trim(p_label),''),(select name from public.companies where id=p_target),'WEONDU kurumu') into v_label;
    end if;

    v_handle:=case
      when nullif(trim(coalesce(p_handle,'')),'') is not null then public.normalize_weondu_handle(p_handle)
      when v_reserved.id is not null and v_reserved.handle is not null then v_reserved.handle
      when v_existing.id is not null then v_existing.handle
      else public.allocate_weondu_handle(v_label)
    end;

    if v_reserved.id is not null then delete from public.weondu_identity_registry where id=v_reserved.id; end if;

    if v_existing.id is not null then
      insert into public.weondu_retired_ids(weondu_id,retired_reason,replaced_by)
      values(v_existing.weondu_id,'Founder-reserved WEONDU ID assignment',v_id)
      on conflict(weondu_id) do nothing;
      update public.weondu_identity_registry
      set weondu_id=v_id,display_label=left(v_label,200),handle=v_handle,
          assigned_by=auth.uid(),assignment_kind='founder_reserved',updated_at=clock_timestamp()
      where id=v_existing.id;
    else
      insert into public.weondu_identity_registry(
        weondu_id,entity_type,user_id,company_id,display_label,handle,assigned_by,assignment_kind
      ) values(
        v_id,p_target_type,
        case when p_target_type='user' then p_target else null end,
        case when p_target_type='company' then p_target else null end,
        left(v_label,200),v_handle,auth.uid(),'founder_reserved'
      );
    end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'founder_reserved_weondu_id_assigned','weondu_identity',
         coalesce(p_target,auth.uid()),
         jsonb_build_object('weondu_id',v_id,'target_type',p_target_type,'label',p_label));
exception when unique_violation then
  raise exception 'WEONDU ID or short name is already assigned';
end
$function$;

create or replace function public.owner_weondu_identity_registry()
returns table(entity_type text,entity_id uuid,display_label text,weondu_id text,weondu_handle text,assignment_kind text,created_at timestamptz)
language plpgsql stable security definer set search_path=public
as $function$
begin
  if not public.platform_owner() then raise exception 'platform owner access required'; end if;
  return query
  select r.entity_type,coalesce(r.user_id,r.company_id),r.display_label,r.weondu_id,
         case when r.handle is null then null else 'W:'||lower(r.handle) end,
         r.assignment_kind,r.created_at
  from public.weondu_identity_registry r
  order by r.weondu_id;
end
$function$;

create or replace function public.owner_weondu_identity_candidates()
returns table(target_type text,target_id uuid,display_label text,current_weondu_id text,weondu_handle text)
language plpgsql stable security definer set search_path=public
as $function$
begin
  if not public.platform_owner() then raise exception 'platform owner access required'; end if;
  return query
  select 'user'::text,p.id,coalesce(p.full_name,'WEONDU kullanıcısı'),r.weondu_id,
         case when r.handle is null then null else 'W:'||lower(r.handle) end
  from public.profiles p left join public.weondu_identity_registry r on r.user_id=p.id
  where p.is_active
  union all
  select 'company'::text,c.id,c.name,r.weondu_id,
         case when r.handle is null then null else 'W:'||lower(r.handle) end
  from public.companies c left join public.weondu_identity_registry r on r.company_id=c.id
  where c.is_active
  order by 1,3;
end
$function$;

grant execute on function public.public_weondu_identity(text,uuid) to anon,authenticated;
grant execute on function public.resolve_weondu_identity(text) to anon,authenticated;
grant execute on function public.my_weondu_identity() to authenticated;
grant execute on function public.current_company_weondu_identity() to authenticated;
grant execute on function public.set_my_weondu_handle(text,uuid) to authenticated;
grant execute on function public.owner_assign_reserved_weondu_id(text,text,uuid,text,text) to authenticated;
grant execute on function public.owner_weondu_identity_registry() to authenticated;
grant execute on function public.owner_weondu_identity_candidates() to authenticated;

revoke execute on function public.allocate_weondu_id(text) from public,anon,authenticated;
revoke execute on function public.allocate_weondu_handle(text) from public,anon,authenticated;
revoke execute on function public.ensure_weondu_identity(text,uuid,text) from public,anon,authenticated;

comment on table public.weondu_identity_registry is
'Human-facing WEONDU identity registry. K/C + 8 digits are permanent public references; UUID remains the internal relational key.';
comment on function public.owner_assign_reserved_weondu_id(text,text,uuid,text,text) is
'Only the active platform owner may assign K00000001-K00000099 or C00000001-C00000099. This authority is not delegated to platform admins.';

commit;
