begin;

-- WEONDU Work RLS recursion fix.
-- Visibility decisions use SECURITY DEFINER helpers so job_postings and job_applications
-- policies do not query each other recursively.

create or replace function public.work_user_has_application(p_job uuid,p_user uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select (p_user=auth.uid() or public.is_admin()) and exists(
    select 1
    from public.job_applications a
    where a.job_id=p_job and a.applicant_id=p_user
  )
$$;

create or replace function public.work_user_can_view_job_applicants(p_job uuid,p_user uuid)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare j_company uuid;
begin
  if p_user<>auth.uid() and not public.is_admin() then return false; end if;
  select j.company_id into j_company from public.job_postings j where j.id=p_job;
  if j_company is null then return false; end if;

  if exists(select 1 from public.profiles p where p.id=p_user and p.role='admin' and p.is_active)
  then return true; end if;

  if not exists(
    select 1 from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=j_company and cm.user_id=p_user
  ) then return false; end if;

  return public.company_user_has_permission(j_company,p_user,'work.applicant_view');
end $$;

create or replace function public.work_user_can_manage_job(p_job uuid,p_user uuid)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare j_company uuid;
begin
  select j.company_id into j_company from public.job_postings j where j.id=p_job;
  if j_company is null then return false; end if;

  if exists(select 1 from public.profiles p where p.id=p_user and p.role='admin' and p.is_active)
  then return true; end if;

  if not exists(
    select 1 from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=j_company and cm.user_id=p_user
  ) then return false; end if;

  return public.company_user_has_permission(j_company,p_user,'work.job_manage')
    or public.company_user_has_permission(j_company,p_user,'work.applicant_view')
    or public.company_user_has_permission(j_company,p_user,'work.job_publish');
end $$;

drop policy if exists job_postings_read on public.job_postings;
create policy job_postings_read on public.job_postings
for select to authenticated using(
  public.is_active_user() and (
    status='published'
    or public.is_admin()
    or public.work_user_has_application(id,auth.uid())
    or public.work_user_can_manage_job(id,auth.uid())
  )
);

drop policy if exists job_applications_read on public.job_applications;
create policy job_applications_read on public.job_applications
for select to authenticated using(
  public.is_active_user() and (
    applicant_id=auth.uid()
    or public.is_admin()
    or public.work_user_can_view_job_applicants(job_id,auth.uid())
  )
);

revoke execute on function
  public.work_user_has_application(uuid,uuid),
  public.work_user_can_view_job_applicants(uuid,uuid),
  public.work_user_can_manage_job(uuid,uuid)
from public,anon;

grant execute on function
  public.work_user_has_application(uuid,uuid),
  public.work_user_can_view_job_applicants(uuid,uuid),
  public.work_user_can_manage_job(uuid,uuid)
to authenticated;

commit;
