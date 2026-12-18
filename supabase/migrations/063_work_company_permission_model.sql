begin;

-- WEONDU Work — explicit company permission model.
alter table public.company_permissions drop constraint if exists company_permission_group;
alter table public.company_permissions
  add constraint company_permission_group
  check(group_code in ('company','trade','transaction','approval','compliance','finance','work'));

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('work.job_publish','İş İlanı Yayınla','Şirket adına yeni WEONDU Work ilanı oluşturabilir.','work',170),
  ('work.job_manage','İş İlanını Yönet','Şirket ilanlarının yayın, kapanış ve dolu durumlarını yönetebilir.','work',180),
  ('work.applicant_view','Adayları Gör','Şirket ilanlarına gelen başvuruları ve aday profil sinyallerini görebilir.','work',190),
  ('work.application_review','Başvuru Sürecini Yürüt','Başvuruları incelemede ve kısa listede durumlarına taşıyabilir.','work',200),
  ('work.application_decide','Başvuru Kararı Ver','Şirket adına başvuruyu kabul veya sonuçlandırma kararı verebilir.','work',210)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_roles(code,name,description,sort_order,is_system) values
  ('hr_recruitment','İnsan Kaynakları / İşe Alım','WEONDU Work ilan, aday inceleme ve işe alım akışlarını yetki sınırları içinde yürütür.',80,true)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,sort_order=excluded.sort_order,is_system=excluded.is_system;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','work.job_publish'),
  ('manager','work.job_manage'),
  ('manager','work.applicant_view'),
  ('manager','work.application_review'),
  ('manager','work.application_decide'),

  ('hr_recruitment','work.job_publish'),
  ('hr_recruitment','work.job_manage'),
  ('hr_recruitment','work.applicant_view'),
  ('hr_recruitment','work.application_review'),
  ('hr_recruitment','work.application_decide'),

  ('final_authority','work.applicant_view'),
  ('final_authority','work.application_decide')
on conflict do nothing;

drop policy if exists job_postings_read on public.job_postings;
create policy job_postings_read on public.job_postings
for select to authenticated using(
  public.is_active_user() and (
    status='published'
    or public.is_admin()
    or exists(select 1 from public.job_applications a where a.job_id=id and a.applicant_id=auth.uid())
    or (
      company_id=public.current_company_id()
      and (
        public.current_company_has_permission('work.job_publish')
        or public.current_company_has_permission('work.job_manage')
        or public.current_company_has_permission('work.applicant_view')
      )
    )
  )
);

drop policy if exists job_applications_read on public.job_applications;
create policy job_applications_read on public.job_applications
for select to authenticated using(
  public.is_active_user() and (
    applicant_id=auth.uid()
    or public.is_admin()
    or exists(
      select 1 from public.job_postings j
      where j.id=job_id
        and j.company_id=public.current_company_id()
        and public.current_company_has_permission('work.applicant_view')
    )
  )
);

create or replace function public.current_work_company_permissions()
returns table(
  can_publish boolean,
  can_manage_jobs boolean,
  can_view_applicants boolean,
  can_review_applications boolean,
  can_decide_applications boolean
)
language sql stable security definer
set search_path=public
as $$
  select
    public.current_company_has_permission('work.job_publish'),
    public.current_company_has_permission('work.job_manage'),
    public.current_company_has_permission('work.applicant_view'),
    public.current_company_has_permission('work.application_review'),
    public.current_company_has_permission('work.application_decide')
$$;

create or replace function public.create_job_posting_v2(
  p_title text,p_category text,p_employment_type text,p_workplace_type text,p_city text,p_country text,
  p_description text,p_requirements text,p_application_deadline date,p_required_skills text[],
  p_minimum_experience_years integer
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; v uuid; skills text[];
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;

  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('work.job_publish')
  then raise exception 'work.job_publish permission required'; end if;

  skills:=coalesce(
    array(
      select distinct trim(s)
      from unnest(coalesce(p_required_skills,'{}'::text[])) s
      where trim(s)<>''
      limit 20
    ),
    '{}'::text[]
  );

  if p_title is null or char_length(trim(p_title)) not between 3 and 180
     or p_category is null or char_length(trim(p_category)) not between 2 and 120
     or p_employment_type not in ('full_time','part_time','contract','internship','freelance')
     or p_workplace_type not in ('onsite','hybrid','remote')
     or char_length(coalesce(p_city,''))>100
     or p_country is null or char_length(trim(p_country)) not between 2 and 100
     or p_description is null or char_length(trim(p_description)) not between 20 and 10000
     or char_length(coalesce(p_requirements,''))>8000
     or (p_application_deadline is not null and p_application_deadline<current_date)
     or (p_minimum_experience_years is not null and p_minimum_experience_years not between 0 and 70)
     or exists(select 1 from unnest(skills) s where char_length(s)>60)
  then raise exception 'invalid job posting'; end if;

  insert into public.job_postings(
    company_id,created_by,title,category,employment_type,workplace_type,city,country,
    description,requirements,application_deadline,required_skills,minimum_experience_years
  ) values(
    c,auth.uid(),trim(p_title),trim(p_category),p_employment_type,p_workplace_type,
    nullif(trim(coalesce(p_city,'')),''),trim(p_country),trim(p_description),
    nullif(trim(coalesce(p_requirements,'')),''),p_application_deadline,skills,p_minimum_experience_years
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_job_created','job_posting',v,
    jsonb_build_object('company_id',c,'required_skills',skills,'minimum_experience_years',p_minimum_experience_years));

  return v;
end $$;

create or replace function public.submit_job_application(p_job uuid,p_cover_note text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare j public.job_postings; v uuid; existing public.job_applications;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'professional account required'; end if;
  if not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'professional profile required'; end if;
  if char_length(coalesce(p_cover_note,''))>4000 then raise exception 'application note too long'; end if;

  select * into j from public.job_postings where id=p_job for update;
  if j.id is null or j.status<>'published'
     or (j.application_deadline is not null and j.application_deadline<current_date)
  then raise exception 'job not available'; end if;

  select * into existing
  from public.job_applications
  where job_id=p_job and applicant_id=auth.uid()
  for update;

  if existing.id is not null and existing.status<>'withdrawn'
  then raise exception 'application already exists'; end if;

  insert into public.job_applications(job_id,applicant_id,cover_note,status)
  values(p_job,auth.uid(),nullif(trim(coalesce(p_cover_note,'')),''),'submitted')
  on conflict(job_id,applicant_id) do update
  set cover_note=excluded.cover_note,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status,created_at)
  values(v,p_job,auth.uid(),case when existing.id is null then null else existing.status end,'submitted',clock_timestamp());

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'work_application','Yeni iş başvurusu',
    'WEONDU Work ilanınıza yeni bir başvuru geldi.','job_posting',p_job
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id and p.is_active
  where cm.company_id=j.company_id
    and cm.user_id<>auth.uid()
    and public.company_user_has_permission(j.company_id,cm.user_id,'work.applicant_view');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_submitted','job_application',v,jsonb_build_object('job_id',p_job));

  return v;
end $$;

create or replace function public.set_job_posting_status(p_job uuid,p_status text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare j public.job_postings; c uuid;
begin
  if p_status not in ('published','closed','filled','withdrawn')
  then raise exception 'invalid status'; end if;

  select * into j from public.job_postings where id=p_job for update;
  if j.id is null then raise exception 'job not found'; end if;

  c:=public.current_company_id();
  if not public.is_admin()
     and (
       c is null
       or c<>j.company_id
       or not public.current_company_has_permission('work.job_manage')
     )
  then raise exception 'work.job_manage permission required'; end if;

  update public.job_postings
  set status=p_status,
      published_at=case when p_status='published' then coalesce(published_at,clock_timestamp()) else published_at end,
      updated_at=clock_timestamp()
  where id=p_job;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_job_status_changed','job_posting',p_job,
    jsonb_build_object('status',p_status));
end $$;

create or replace function public.set_job_application_status(p_application uuid,p_status text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  a public.job_applications;
  j public.job_postings;
  c uuid;
  allowed boolean:=false;
  required_permission text;
begin
  if p_status not in ('reviewing','shortlisted','accepted','rejected')
  then raise exception 'invalid status'; end if;

  select * into a from public.job_applications where id=p_application for update;
  if a.id is null then raise exception 'application not available'; end if;

  select * into j from public.job_postings where id=a.job_id for update;
  if j.id is null then raise exception 'job not available'; end if;

  required_permission:=case
    when p_status in ('accepted','rejected') then 'work.application_decide'
    else 'work.application_review'
  end;

  c:=public.current_company_id();
  if not public.is_admin()
     and (
       c is null
       or c<>j.company_id
       or not public.current_company_has_permission(required_permission)
     )
  then raise exception '% permission required',required_permission; end if;

  if j.status in ('withdrawn','filled')
  then raise exception 'job is closed to applicant decisions'; end if;

  if a.status='submitted' and p_status in ('reviewing','shortlisted','accepted','rejected') then allowed:=true; end if;
  if a.status='reviewing' and p_status in ('shortlisted','accepted','rejected') then allowed:=true; end if;
  if a.status='shortlisted' and p_status in ('reviewing','accepted','rejected') then allowed:=true; end if;

  if not allowed then raise exception 'invalid application status transition'; end if;

  update public.job_applications
  set status=p_status,updated_at=clock_timestamp()
  where id=a.id;

  insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status)
  values(a.id,a.job_id,auth.uid(),a.status,p_status);

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    a.applicant_id,'work_application_status','İş başvurusu güncellendi',
    case p_status
      when 'reviewing' then 'Başvurunuz incelemeye alındı.'
      when 'shortlisted' then 'Başvurunuz kısa listeye alındı.'
      when 'accepted' then 'Başvurunuz kabul edildi.'
      else 'Başvuru süreci sonuçlandı.'
    end,
    'job_posting',a.job_id
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'work_application_status_changed','job_application',a.id,
    jsonb_build_object('job_id',a.job_id,'from_status',a.status,'to_status',p_status,'permission',required_permission)
  );
end $$;

create or replace function public.work_job_applicant_comparison(p_job uuid)
returns table(
  application_id uuid,
  applicant_id uuid,
  full_name text,
  headline text,
  city text,
  country text,
  skills text[],
  experience_years integer,
  cover_note text,
  status text,
  created_at timestamptz,
  matched_skills text[],
  missing_skills text[],
  required_skill_count integer,
  matched_skill_count integer,
  skill_match_percent integer,
  minimum_experience_years integer,
  experience_ok boolean,
  location_signal boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare j public.job_postings; c uuid;
begin
  select * into j from public.job_postings where id=p_job;
  if j.id is null then raise exception 'job not available'; end if;

  c:=public.current_company_id();
  if not public.is_admin()
     and (
       c is null
       or c<>j.company_id
       or not public.current_company_has_permission('work.applicant_view')
     )
  then raise exception 'work.applicant_view permission required'; end if;

  return query
  select
    a.id,
    a.applicant_id,
    p.full_name,
    pp.headline,
    pp.city,
    pp.country,
    pp.skills,
    pp.experience_years,
    a.cover_note,
    a.status,
    a.created_at,
    coalesce(m.matches,'{}'::text[]),
    coalesce(m.missing,'{}'::text[]),
    cardinality(coalesce(j.required_skills,'{}'::text[])),
    cardinality(coalesce(m.matches,'{}'::text[])),
    case
      when cardinality(coalesce(j.required_skills,'{}'::text[]))=0 then 100
      else round(100.0*cardinality(coalesce(m.matches,'{}'::text[]))/cardinality(j.required_skills))::integer
    end,
    j.minimum_experience_years,
    case
      when j.minimum_experience_years is null then true
      when pp.experience_years is null then false
      else pp.experience_years>=j.minimum_experience_years
    end,
    case
      when j.workplace_type='remote' then true
      when j.city is null then true
      when pp.city is null then false
      else lower(trim(pp.city))=lower(trim(j.city))
    end
  from public.job_applications a
  join public.profiles p on p.id=a.applicant_id
  join public.professional_profiles pp on pp.user_id=a.applicant_id
  left join lateral (
    select
      coalesce(array_agg(req order by req) filter(where has_skill),'{}'::text[]) as matches,
      coalesce(array_agg(req order by req) filter(where not has_skill),'{}'::text[]) as missing
    from (
      select req,
        exists(
          select 1
          from unnest(coalesce(pp.skills,'{}'::text[])) s
          where lower(trim(s))=lower(trim(req))
        ) as has_skill
      from unnest(coalesce(j.required_skills,'{}'::text[])) req
    ) z
  ) m on true
  where a.job_id=p_job
  order by a.created_at asc;
end $$;

revoke execute on function public.current_work_company_permissions() from public,anon;
grant execute on function public.current_work_company_permissions() to authenticated;

commit;
