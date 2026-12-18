begin;

create table if not exists public.user_ui_preferences(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  context_help_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);

alter table public.user_ui_preferences enable row level security;

drop policy if exists user_ui_preferences_self_read on public.user_ui_preferences;
create policy user_ui_preferences_self_read on public.user_ui_preferences
for select to authenticated
using(public.is_active_user() and user_id=auth.uid());

revoke all on public.user_ui_preferences from anon,authenticated;
grant select on public.user_ui_preferences to authenticated;

create or replace function public.set_user_context_help_enabled(p_enabled boolean)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;

  insert into public.user_ui_preferences(user_id,context_help_enabled,updated_at)
  values(auth.uid(),coalesce(p_enabled,true),clock_timestamp())
  on conflict(user_id) do update
  set context_help_enabled=excluded.context_help_enabled,
      updated_at=clock_timestamp();

  return coalesce(p_enabled,true);
end
$$;

revoke execute on function public.set_user_context_help_enabled(boolean) from public,anon;
grant execute on function public.set_user_context_help_enabled(boolean) to authenticated;

commit;
