-- WEONDU Work — transparent applicant review pipeline and status history
begin;

create table if not exists public.job_application_events(
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.job_applications(id) on delete cascade,
  job_id uuid not null references public.job_postings(id) on delete cascade,
  actor_id uuid not null references public.profiles(id),
  from_status text,
  to_status text not null,
  created_at timestamptz not null default now(),
  constraint job_application_event_from_status check(from_status is null or from_status in ('submitted','reviewing','shortlisted','accepted','rejected','withdrawn')),
  constraint job_application_event_to_status check(to_status in ('submitted','reviewing','shortlisted','accepted','rejected','withdrawn'))
);

create index if not exists job_application_events_application_idx
on public.job_application_events(application_id,created_at);

create index if not exists job_application_events_job_idx
on public.job_application_events(job_id,created_at desc);

alter table public.job_application_events enable row level security;

drop policy if exists job_application_events_read on public.job_application_events;
create policy job_application_events_read on public.job_application_events
for select to authenticated using(
  (select public.is_active_user())
  and exists(
    select 1
    from public.job_applications a
    join public.job_postings j on j.id=a.job_id
    where a.id=job_application_events.application_id
      and (
        a.applicant_id=(select auth.uid())
        or (select public.is_admin())
        or (select public.is_company_member(j.company_id))
      )
  )
);

revoke all on public.job_application_events from anon,authenticated;
grant select on public.job_application_events to authenticated;

insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status,created_at)
select a.id,a.job_id,a.applicant_id,null,a.status,a.created_at
from public.job_applications a
where not exists(
  select 1 from public.job_application_events e where e.application_id=a.id
);

create or replace function public.submit_job_application(p_job uuid,p_cover_note text)
returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  j public.job_postings;
  v uuid;
  existing public.job_applications;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'professional account required'; end if;

  if not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'professional profile required'; end if;

  if char_length(coalesce(p_cover_note,''))>4000
  then raise exception 'application note too long'; end if;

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
  where cm.company_id=j.company_id and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_submitted','job_application',v,jsonb_build_object('job_id',p_job));

  return v;
end $$;

create or replace function public.withdraw_job_application(p_application uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare a public.job_applications;
begin
  select * into a
  from public.job_applications
  where id=p_application and applicant_id=auth.uid()
  for update;

  if a.id is null or a.status not in ('submitted','reviewing','shortlisted')
  then raise exception 'application cannot be withdrawn'; end if;

  update public.job_applications
  set status='withdrawn',updated_at=clock_timestamp()
  where id=a.id;

  insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status)
  values(a.id,a.job_id,auth.uid(),a.status,'withdrawn');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_withdrawn','job_application',a.id,jsonb_build_object('job_id',a.job_id));
end $$;

create or replace function public.set_job_application_status(p_application uuid,p_status text)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  a public.job_applications;
  j public.job_postings;
  allowed boolean:=false;
begin
  if p_status not in ('reviewing','shortlisted','accepted','rejected')
  then raise exception 'invalid status'; end if;

  select * into a from public.job_applications where id=p_application for update;
  if a.id is null then raise exception 'application not available'; end if;

  select * into j from public.job_postings where id=a.job_id for update;
  if j.id is null or not (public.is_company_member(j.company_id) or public.is_admin())
  then raise exception 'not authorized'; end if;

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
    a.applicant_id,
    'work_application_status',
    'İş başvurusu güncellendi',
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
    jsonb_build_object('job_id',a.job_id,'from_status',a.status,'to_status',p_status)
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
declare j public.job_postings;
begin
  select * into j from public.job_postings where id=p_job;
  if j.id is null or not (public.is_company_member(j.company_id) or public.is_admin())
  then raise exception 'not authorized'; end if;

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

create or replace function public.my_work_applications()
returns table(
  application_id uuid,
  job_id uuid,
  job_title text,
  company_name text,
  city text,
  country text,
  employment_type text,
  workplace_type text,
  application_status text,
  job_status text,
  applied_at timestamptz,
  updated_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'professional account required'; end if;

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

revoke execute on function public.work_job_applicant_comparison(uuid),
  public.my_work_applications()
from public,anon;

grant execute on function public.work_job_applicant_comparison(uuid),
  public.my_work_applications()
to authenticated;

commit;
