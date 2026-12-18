begin;

create or replace function public.upsert_professional_profile(
  p_headline text,p_city text,p_country text,p_summary text,p_skills text[],p_experience_years integer,
  p_open_to_work boolean,p_remote_ok boolean,p_portfolio_url text,p_linkedin_url text,p_phone text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare v_skills text[];
begin
  if not exists(
    select 1 from public.profiles
    where id=auth.uid() and is_active and role<>'admin'
  ) then raise exception 'not authorized'; end if;

  v_skills:=coalesce(
    array(
      select distinct trim(s)
      from unnest(coalesce(p_skills,'{}'::text[])) s
      where trim(s)<>''
      limit 25
    ),
    '{}'::text[]
  );

  if p_headline is null or char_length(trim(p_headline)) not between 2 and 160
     or char_length(coalesce(p_city,''))>100
     or p_country is null or char_length(trim(p_country)) not between 2 and 100
     or char_length(coalesce(p_summary,''))>4000
     or (p_experience_years is not null and p_experience_years not between 0 and 70)
     or exists(select 1 from unnest(v_skills) s where char_length(s)>60)
     or char_length(coalesce(p_portfolio_url,''))>500
     or char_length(coalesce(p_linkedin_url,''))>500
     or char_length(coalesce(p_phone,''))>40
  then raise exception 'invalid professional profile'; end if;

  insert into public.professional_profiles(
    user_id,headline,city,country,summary,skills,experience_years,open_to_work,remote_ok,portfolio_url,linkedin_url
  ) values(
    auth.uid(),trim(p_headline),nullif(trim(coalesce(p_city,'')),''),trim(p_country),
    nullif(trim(coalesce(p_summary,'')),''),v_skills,p_experience_years,coalesce(p_open_to_work,true),
    coalesce(p_remote_ok,false),nullif(trim(coalesce(p_portfolio_url,'')),''),nullif(trim(coalesce(p_linkedin_url,'')),'')
  )
  on conflict(user_id) do update set
    headline=excluded.headline,city=excluded.city,country=excluded.country,summary=excluded.summary,skills=excluded.skills,
    experience_years=excluded.experience_years,open_to_work=excluded.open_to_work,remote_ok=excluded.remote_ok,
    portfolio_url=excluded.portfolio_url,linkedin_url=excluded.linkedin_url,updated_at=clock_timestamp();

  update public.profiles
  set job_title=trim(p_headline),phone=nullif(trim(coalesce(p_phone,'')),'')
  where id=auth.uid();

  return auth.uid();
end $$;

create or replace function public.submit_job_application(p_job uuid,p_cover_note text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare j public.job_postings; v uuid; existing public.job_applications;
begin
  if not exists(
    select 1 from public.profiles
    where id=auth.uid() and is_active and role<>'admin'
  ) then raise exception 'active user account required'; end if;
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

create or replace function public.professional_job_fit(p_job uuid)
returns table(
  matched_skills text[],
  missing_skills text[],
  required_skill_count integer,
  matched_skill_count integer,
  skill_match_percent integer,
  minimum_experience_years integer,
  candidate_experience_years integer,
  experience_ok boolean,
  location_signal boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare j public.job_postings; pp public.professional_profiles; matches text[]; missing text[];
begin
  if not exists(
    select 1 from public.profiles
    where id=auth.uid() and is_active and role<>'admin'
  ) then raise exception 'active user account required'; end if;

  select * into pp from public.professional_profiles where user_id=auth.uid();
  if pp.user_id is null then raise exception 'professional profile required'; end if;

  select * into j from public.job_postings
  where id=p_job and (status='published' or public.has_work_application(id));
  if j.id is null then raise exception 'job not available'; end if;

  select coalesce(array_agg(req order by req),'{}'::text[]) into matches
  from unnest(coalesce(j.required_skills,'{}'::text[])) req
  where exists(
    select 1 from unnest(coalesce(pp.skills,'{}'::text[])) s
    where lower(trim(s))=lower(trim(req))
  );

  select coalesce(array_agg(req order by req),'{}'::text[]) into missing
  from unnest(coalesce(j.required_skills,'{}'::text[])) req
  where not exists(
    select 1 from unnest(coalesce(pp.skills,'{}'::text[])) s
    where lower(trim(s))=lower(trim(req))
  );

  return query
  select
    matches,
    missing,
    cardinality(coalesce(j.required_skills,'{}'::text[])),
    cardinality(matches),
    case when cardinality(coalesce(j.required_skills,'{}'::text[]))=0 then 100
         else round(100.0*cardinality(matches)/cardinality(j.required_skills))::integer end,
    j.minimum_experience_years,
    pp.experience_years,
    case when j.minimum_experience_years is null then true
         when pp.experience_years is null then false
         else pp.experience_years>=j.minimum_experience_years end,
    case when j.workplace_type='remote' then true
         when j.city is null then true
         when pp.city is null then false
         else lower(trim(pp.city))=lower(trim(j.city)) end;
end $$;

create or replace function public.my_work_applications()
returns table(
  application_id uuid,job_id uuid,job_title text,company_name text,city text,country text,
  employment_type text,workplace_type text,application_status text,job_status text,
  applied_at timestamptz,updated_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not exists(
    select 1 from public.profiles
    where id=auth.uid() and is_active and role<>'admin'
  ) then raise exception 'active user account required'; end if;

  return query
  select
    a.id,j.id,j.title,c.name,j.city,j.country,j.employment_type,j.workplace_type,
    a.status,j.status,a.created_at,a.updated_at
  from public.job_applications a
  join public.job_postings j on j.id=a.job_id
  join public.companies c on c.id=j.company_id
  where a.applicant_id=auth.uid()
  order by a.updated_at desc;
end $$;

commit;