begin;

create or replace function public.admin_campaign_target_directory()
returns table(
  target_kind text,
  target_id uuid,
  label text,
  company_name text,
  city text,
  sector text
)
language sql
stable
security definer
set search_path=public
as $$
  select
    'person'::text,
    p.id,
    coalesce(nullif(trim(p.full_name),''),'Kullanıcı')::text,
    coalesce(c.name,'')::text,
    coalesce(c.city,'')::text,
    coalesce(c.sector,'')::text
  from public.profiles p
  left join lateral (
    select co.name,co.city,co.sector
    from public.company_members cm
    join public.companies co on co.id=cm.company_id
    where cm.user_id=p.id
    order by co.name
    limit 1
  ) c on true
  where p.is_active and public.platform_owner()

  union all

  select
    'company'::text,
    c.id,
    c.name::text,
    c.name::text,
    coalesce(c.city,'')::text,
    coalesce(c.sector,'')::text
  from public.companies c
  where c.is_active and public.platform_owner()

  order by 1,3
$$;

revoke execute on function public.admin_campaign_target_directory() from public,anon,authenticated;
grant execute on function public.admin_campaign_target_directory() to authenticated;

commit;