begin;

alter table public.job_postings
  add column if not exists required_skills text[] not null default '{}'::text[],
  add column if not exists minimum_experience_years integer;

do $$
begin
  if not exists(select 1 from pg_constraint where conname='job_required_skills_count') then
    alter table public.job_postings
      add constraint job_required_skills_count check(cardinality(required_skills)<=20);
  end if;
  if not exists(select 1 from pg_constraint where conname='job_minimum_experience') then
    alter table public.job_postings
      add constraint job_minimum_experience check(minimum_experience_years is null or minimum_experience_years between 0 and 70);
  end if;
end $$;

create or replace function public.create_job_posting_v2(
  p_title text,p_category text,p_employment_type text,p_workplace_type text,p_city text,p_country text,
  p_description text,p_requirements text,p_application_deadline date,p_required_skills text[],
  p_minimum_experience_years integer
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare c uuid; v uuid; skills text[];
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;

  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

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

drop function if exists public.public_work_job_detail_v2(uuid);
create function public.public_work_job_detail_v2(p_id uuid)
returns table(
  id uuid,company_name text,title text,category text,employment_type text,workplace_type text,
  city text,country text,description text,requirements text,required_skills text[],
  minimum_experience_years integer,application_deadline date,published_at timestamptz
)
language sql
stable
security definer
set search_path=public
as $$
  select j.id,c.name,j.title,j.category,j.employment_type,j.workplace_type,j.city,j.country,
         j.description,j.requirements,j.required_skills,j.minimum_experience_years,
         j.application_deadline,j.published_at
  from public.job_postings j
  join public.companies c on c.id=j.company_id and c.is_active
  where j.id=p_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
$$;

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
language plpgsql
stable
security definer
set search_path=public
as $$
declare j public.job_postings; pp public.professional_profiles; matches text[]; missing text[];
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'professional account required'; end if;

  select * into pp from public.professional_profiles where user_id=auth.uid();
  if pp.user_id is null then raise exception 'professional profile required'; end if;

  select * into j from public.job_postings
  where id=p_job
    and (
      status='published'
      or public.has_work_application(id)
    );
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
    case
      when cardinality(coalesce(j.required_skills,'{}'::text[]))=0 then 100
      else round(100.0*cardinality(matches)/cardinality(j.required_skills))::integer
    end,
    j.minimum_experience_years,
    pp.experience_years,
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
    end;
end $$;

revoke execute on function public.create_job_posting_v2(text,text,text,text,text,text,text,text,date,text[],integer) from public,anon;
grant execute on function public.create_job_posting_v2(text,text,text,text,text,text,text,text,date,text[],integer) to authenticated;

revoke execute on function public.public_work_job_detail_v2(uuid) from public;
grant execute on function public.public_work_job_detail_v2(uuid) to anon,authenticated;

revoke execute on function public.professional_job_fit(uuid) from public,anon;
grant execute on function public.professional_job_fit(uuid) to authenticated;

commit;