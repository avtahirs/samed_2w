begin;

create or replace function public.retire_weondu_user_identity()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_id text;
begin
  select r.weondu_id into v_id
  from public.weondu_identity_registry r
  where r.user_id=old.id
  for update;

  if v_id is not null then
    insert into public.weondu_retired_ids(weondu_id,retired_reason)
    values(v_id,'User account deleted')
    on conflict(weondu_id) do nothing;
    delete from public.weondu_identity_registry where user_id=old.id;
  end if;
  return old;
end
$function$;

create or replace function public.retire_weondu_company_identity()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_id text;
begin
  select r.weondu_id into v_id
  from public.weondu_identity_registry r
  where r.company_id=old.id
  for update;

  if v_id is not null then
    insert into public.weondu_retired_ids(weondu_id,retired_reason)
    values(v_id,'Company or institution deleted')
    on conflict(weondu_id) do nothing;
    delete from public.weondu_identity_registry where company_id=old.id;
  end if;
  return old;
end
$function$;

drop trigger if exists trg_retire_weondu_user_identity on public.profiles;
create trigger trg_retire_weondu_user_identity
before delete on public.profiles
for each row execute function public.retire_weondu_user_identity();

drop trigger if exists trg_retire_weondu_company_identity on public.companies;
create trigger trg_retire_weondu_company_identity
before delete on public.companies
for each row execute function public.retire_weondu_company_identity();

comment on table public.weondu_retired_ids is
'WEONDU IDs are never recycled. IDs are moved here when an account/entity is deleted or when an automatic ID is replaced by a founder-reserved ID.';

commit;
