begin;

alter table public.profiles
  add column if not exists preferred_language text not null default 'tr';

alter table public.profiles
  drop constraint if exists profiles_preferred_language_check;

alter table public.profiles
  add constraint profiles_preferred_language_check
  check(preferred_language in ('tr','en'));

create or replace function public.set_preferred_language(p_language text)
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  if auth.uid() is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_language not in ('tr','en')
  then raise exception 'unsupported language'; end if;

  update public.profiles
  set preferred_language=p_language,
      updated_at=clock_timestamp()
  where id=auth.uid();
end
$$;

revoke execute on function public.set_preferred_language(text) from public,anon;
grant execute on function public.set_preferred_language(text) to authenticated;

commit;
