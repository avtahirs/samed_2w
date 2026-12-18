begin;

-- WEONDU acting context
-- One natural-person account may act personally or on behalf of an authorized company.
-- Existing company users keep their current company context after migration.

alter table public.profiles
  add column if not exists active_company_id uuid references public.companies(id) on delete set null;

create index if not exists profiles_active_company_idx
  on public.profiles(active_company_id)
  where active_company_id is not null;

update public.profiles p
set active_company_id=cm.company_id,
    updated_at=clock_timestamp()
from public.company_members cm
where cm.user_id=p.id
  and p.active_company_id is null
  and p.is_active;

create or replace function public.current_company_id()
returns uuid
language sql
stable
security definer
set search_path=public
as $$
  select p.active_company_id
  from public.profiles p
  join public.company_members cm
    on cm.user_id=p.id
   and cm.company_id=p.active_company_id
  join public.companies c
    on c.id=cm.company_id
   and c.is_active
  where p.id=auth.uid()
    and p.is_active
  limit 1
$$;

create or replace function public.my_acting_contexts()
returns table(
  context_type text,
  company_id uuid,
  display_name text,
  is_active boolean
)
language sql
stable
security definer
set search_path=public
as $$
  with current_ctx as (
    select public.current_company_id() as company_id
  )
  select x.context_type,x.company_id,x.display_name,x.is_active
  from (
    select
      'personal'::text as context_type,
      null::uuid as company_id,
      coalesce(nullif(trim(p.full_name),''),'WEONDU kullanıcısı')::text as display_name,
      (select company_id is null from current_ctx) as is_active
    from public.profiles p
    where p.id=auth.uid() and p.is_active

    union all

    select
      'company'::text as context_type,
      c.id as company_id,
      c.name::text as display_name,
      c.id=(select company_id from current_ctx) as is_active
    from public.company_members cm
    join public.companies c on c.id=cm.company_id and c.is_active
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.user_id=auth.uid()
  ) x
  order by case when x.context_type='personal' then 0 else 1 end,x.display_name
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

  select active_company_id into old_company
  from public.profiles
  where id=auth.uid()
  for update;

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
      updated_at=clock_timestamp()
  where id=old.user_id
    and active_company_id=old.company_id;
  return old;
end
$$;

drop trigger if exists trg_clear_active_company_after_membership_delete on public.company_members;
create trigger trg_clear_active_company_after_membership_delete
after delete on public.company_members
for each row execute function public.clear_active_company_after_membership_delete();

revoke execute on function public.my_acting_contexts() from public,anon;
revoke execute on function public.set_active_context(uuid) from public,anon;
grant execute on function public.my_acting_contexts() to authenticated;
grant execute on function public.set_active_context(uuid) to authenticated;

commit;
