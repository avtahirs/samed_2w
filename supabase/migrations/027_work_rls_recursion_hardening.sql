begin;

create or replace function public.has_work_application(p_job uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.job_applications a
    where a.job_id=p_job and a.applicant_id=auth.uid()
  )
$$;

create or replace function public.owns_work_job(p_job uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.job_postings j
    where j.id=p_job and public.is_company_member(j.company_id)
  )
$$;

drop policy if exists job_postings_read on public.job_postings;
create policy job_postings_read on public.job_postings
for select to authenticated using(
  public.is_active_user() and (
    status='published'
    or public.is_admin()
    or public.is_company_member(company_id)
    or public.has_work_application(id)
  )
);

drop policy if exists job_applications_read on public.job_applications;
create policy job_applications_read on public.job_applications
for select to authenticated using(
  public.is_active_user() and (
    applicant_id=auth.uid()
    or public.is_admin()
    or public.owns_work_job(job_id)
  )
);

revoke execute on function public.has_work_application(uuid),public.owns_work_job(uuid) from public,anon;
grant execute on function public.has_work_application(uuid),public.owns_work_job(uuid) to authenticated;

commit;