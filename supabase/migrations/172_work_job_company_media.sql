begin;

create or replace function public.public_work_job_company_media(p_jobs uuid[])
returns table(job_id uuid,company_id uuid,logo_path text)
language sql stable security definer set search_path=public
as $$
  select j.id,j.company_id,c.logo_path
  from public.job_postings j
  join public.companies c on c.id=j.company_id and c.is_active
  where j.id=any(coalesce(p_jobs,'{}'::uuid[]))
    and j.status in ('published','paused','filled','closed')
$$;

grant execute on function public.public_work_job_company_media(uuid[]) to anon,authenticated;

commit;
