begin;

-- Backward-compatible explicit personal/company context.
-- Until a user explicitly chooses Personal, existing company membership keeps Business behavior.

alter table public.profiles
  add column if not exists personal_context_active boolean not null default false;

create or replace function public.current_company_id()
returns uuid
language sql
stable
security definer
set search_path=public
as $$
  select case
    when p.personal_context_active then null::uuid
    when p.active_company_id is not null
      and exists(
        select 1
        from public.company_members cm
        join public.companies c on c.id=cm.company_id and c.is_active
        where cm.user_id=p.id and cm.company_id=p.active_company_id
      )
      then p.active_company_id
    else (
      select cm.company_id
      from public.company_members cm
      join public.companies c on c.id=cm.company_id and c.is_active
      where cm.user_id=p.id
      order by cm.company_id
      limit 1
    )
  end
  from public.profiles p
  where p.id=auth.uid() and p.is_active
$$;

create or replace function public.set_active_context(p_company uuid default null)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  old_company uuid;
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  old_company:=public.current_company_id();

  if p_company is not null then
    if not exists(
      select 1
      from public.company_members cm
      join public.companies c on c.id=cm.company_id and c.is_active
      where cm.user_id=auth.uid()
        and cm.company_id=p_company
    )
    then raise exception 'company context not available'; end if;
  end if;

  update public.profiles
  set active_company_id=p_company,
      personal_context_active=(p_company is null),
      updated_at=clock_timestamp()
  where id=auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),
    'active_context_changed',
    case when p_company is null then 'profile' else 'company' end,
    coalesce(p_company,auth.uid()),
    jsonb_build_object(
      'previous_company_id',old_company,
      'active_company_id',p_company,
      'context_type',case when p_company is null then 'personal' else 'company' end
    )
  );
end
$$;

create or replace function public.clear_active_company_after_membership_delete()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
begin
  update public.profiles
  set active_company_id=null,
      personal_context_active=false,
      updated_at=clock_timestamp()
  where id=old.user_id
    and active_company_id=old.company_id;
  return old;
end
$$;

commit;
