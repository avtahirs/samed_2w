begin;

create table if not exists public.platform_owners(
  user_id uuid primary key references public.profiles(id) on delete restrict,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.platform_owners enable row level security;
revoke all on public.platform_owners from public,anon,authenticated;

-- Preserve existing installations where the legacy admin role represented the owner.
insert into public.platform_owners(user_id)
select p.id
from public.profiles p
where p.role='admin' and p.is_active
on conflict(user_id) do nothing;

-- Do not infer ownership from account count. New environments must provision
-- the first platform owner explicitly; only legacy admin-role owners are migrated above.

create or replace function public.platform_owner()
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.platform_owners o
    join public.profiles p on p.id=o.user_id
    where o.user_id=auth.uid()
      and o.active
      and p.is_active
  )
$$;

revoke execute on function public.platform_owner() from public,anon,authenticated;
grant execute on function public.platform_owner() to authenticated;

commit;
