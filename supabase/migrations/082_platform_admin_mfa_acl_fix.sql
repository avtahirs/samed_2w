begin;

create or replace function public.platform_has_permission(p_permission text)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare perms text[];
declare is_active boolean;
declare expiry timestamptz;
declare manage_code text;
begin
  if auth.uid() is null then return false; end if;
  if coalesce(auth.jwt()->>'aal','')<>'aal2' then return false; end if;

  if public.platform_owner() then return true; end if;

  select m.permissions,m.active,m.expires_at
  into perms,is_active,expiry
  from public.platform_admin_members m
  join public.profiles p on p.id=m.user_id and p.is_active
  where m.user_id=auth.uid();

  if not coalesce(is_active,false) or (expiry is not null and expiry<=clock_timestamp()) then
    return false;
  end if;

  if p_permission=any(coalesce(perms,'{}'::text[])) then return true; end if;

  if p_permission like '%.view' then
    manage_code:=replace(p_permission,'.view','.manage');
    if manage_code=any(coalesce(perms,'{}'::text[])) then return true; end if;
  end if;

  if p_permission='reports.view' and ('reports.financial'=any(coalesce(perms,'{}'::text[])) or 'reports.manage'=any(coalesce(perms,'{}'::text[]))) then return true; end if;
  if p_permission='reports.financial' and 'reports.manage'=any(coalesce(perms,'{}'::text[])) then return true; end if;
  if p_permission='messages.view' and 'messages.reply'=any(coalesce(perms,'{}'::text[])) then return true; end if;

  return false;
end $$;

create or replace function public.platform_has_any_permission(p_permissions text[])
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from unnest(coalesce(p_permissions,'{}'::text[])) x
    where public.platform_has_permission(x)
  )
$$;

create or replace function public.owner_set_platform_admin_access(
  p_user uuid,
  p_permissions text[],
  p_active boolean,
  p_expires_at timestamptz,
  p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'reports.view','reports.financial','reports.manage',
    'billing.view','billing.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'audit.view',
    'trade.view','trade.manage',
    'operations.view','operations.manage',
    'system.view','system.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active) then raise exception 'active user required'; end if;
  if exists(select 1 from public.profiles where id=p_user and role='admin') then raise exception 'owner accounts are not delegated accounts'; end if;
  if cardinality(coalesce(p_permissions,'{}'::text[]))<1 then raise exception 'at least one permission required'; end if;
  if exists(select 1 from unnest(p_permissions) x where not (x=any(allowed))) then raise exception 'invalid platform permission'; end if;
  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active then raise exception 'active access expiry must be in the future'; end if;
  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;

  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(p_user,array(select distinct x from unnest(p_permissions) x order by x),p_active,p_expires_at,nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp())
  on conflict(user_id) do update set
    permissions=excluded.permissions,
    active=excluded.active,
    expires_at=excluded.expires_at,
    note=excluded.note,
    assigned_by=auth.uid(),
    updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),
    'new_permissions',to_jsonb(p_permissions),
    'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at
  ));
end $$;

revoke execute on function public.platform_has_permission(text),public.platform_has_any_permission(text[]) from public,anon;
grant execute on function public.platform_has_permission(text),public.platform_has_any_permission(text[]) to authenticated;

revoke execute on function public.owner_set_platform_admin_access(uuid,text[],boolean,timestamptz,text) from public,anon,authenticated;
grant execute on function public.owner_set_platform_admin_access(uuid,text[],boolean,timestamptz,text) to authenticated;

commit;
