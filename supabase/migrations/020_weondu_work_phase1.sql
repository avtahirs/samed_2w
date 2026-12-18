
begin;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  r public.user_role;
begin
  r:=case new.raw_user_meta_data->>'role'
        when 'provider' then 'provider'::public.user_role
        when 'professional' then 'professional'::public.user_role
        else 'customer'::public.user_role
      end;

  insert into public.profiles(id,role,full_name)
  values(new.id,r,left(new.raw_user_meta_data->>'full_name',150));

  insert into public.notification_preferences(user_id)
  values(new.id);

  if coalesce(new.raw_user_meta_data->>'privacy_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'privacy_notice_seen',left(new.raw_user_meta_data->>'privacy_version',100),true,'signup');
  end if;

  if coalesce(new.raw_user_meta_data->>'terms_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'terms_accepted',left(new.raw_user_meta_data->>'terms_version',100),true,'signup');
  end if;

  if r='provider' and coalesce(new.raw_user_meta_data->>'provider_terms_version','')<>'' then
    insert into public.legal_consents(user_id,consent_type,version,granted,source)
    values(new.id,'provider_terms_accepted',left(new.raw_user_meta_data->>'provider_terms_version',100),true,'signup');
  end if;

  return new;
end $$;

create or replace function public.create_company_profile_for_current_user(
  p_name text,p_city text,p_sector text,p_website text,p_tax text,p_address text,p_job_title text,p_phone text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare v_company uuid; v_role public.user_role;
begin
 select role into v_role from public.profiles where id=auth.uid() and is_active for update;
 if v_role is null or v_role not in ('customer','provider') then raise exception 'not authorized'; end if;
 if exists(select 1 from public.company_members where user_id=auth.uid()) then raise exception 'membership already exists'; end if;
 if p_name is null or length(trim(p_name)) not between 2 and 200 or p_city is null or length(trim(p_city)) not between 2 and 100
 or length(coalesce(p_sector,''))>160 or length(coalesce(p_website,''))>300 or length(coalesce(p_tax,''))>30
 or length(coalesce(p_address,''))>500 or length(coalesce(p_job_title,''))>120 or length(coalesce(p_phone,''))>40 then raise exception 'invalid company data'; end if;
 insert into public.companies(name,city,sector,website,tax_number,address)
 values(trim(p_name),trim(p_city),nullif(trim(p_sector),''),nullif(trim(p_website),''),nullif(trim(p_tax),''),nullif(trim(p_address),'')) returning id into v_company;
 insert into public.company_members(company_id,user_id,member_role) values(v_company,auth.uid(),case when v_role='provider' then 'provider_admin' else 'company_admin' end);
 update public.profiles set job_title=nullif(trim(p_job_title),''),phone=nullif(trim(p_phone),'') where id=auth.uid();
 if v_role='provider' then insert into public.service_providers(company_id,public_name) values(v_company,trim(p_name)); end if;
 return v_company;
end $$;

create table if not exists public.professional_profiles(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  headline text not null,
  city text,
  country text not null default 'TÜRKİYE',
  summary text,
  skills text[] not null default '{}'::text[],
  experience_years integer,
  open_to_work boolean not null default true,
  remote_ok boolean not null default false,
  portfolio_url text,
  linkedin_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint professional_headline_len check(char_length(headline) between 2 and 160),
  constraint professional_city_len check(city is null or char_length(city)<=100),
  constraint professional_country_len check(char_length(country) between 2 and 100),
  constraint professional_summary_len check(summary is null or char_length(summary)<=4000),
  constraint professional_skills_count check(cardinality(skills)<=25),
  constraint professional_experience check(experience_years is null or experience_years between 0 and 70),
  constraint professional_portfolio_len check(portfolio_url is null or char_length(portfolio_url)<=500),
  constraint professional_linkedin_len check(linkedin_url is null or char_length(linkedin_url)<=500)
);

create table if not exists public.job_postings(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  title text not null,
  category text not null,
  employment_type text not null,
  workplace_type text not null,
  city text,
  country text not null default 'TÜRKİYE',
  description text not null,
  requirements text,
  application_deadline date,
  status text not null default 'published',
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint job_title_len check(char_length(title) between 3 and 180),
  constraint job_category_len check(char_length(category) between 2 and 120),
  constraint job_employment_type check(employment_type in ('full_time','part_time','contract','internship','freelance')),
  constraint job_workplace_type check(workplace_type in ('onsite','hybrid','remote')),
  constraint job_city_len check(city is null or char_length(city)<=100),
  constraint job_country_len check(char_length(country) between 2 and 100),
  constraint job_description_len check(char_length(description) between 20 and 10000),
  constraint job_requirements_len check(requirements is null or char_length(requirements)<=8000),
  constraint job_status check(status in ('published','closed','filled','withdrawn'))
);

create table if not exists public.job_applications(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.job_postings(id) on delete cascade,
  applicant_id uuid not null references public.profiles(id) on delete cascade,
  cover_note text,
  status text not null default 'submitted',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(job_id,applicant_id),
  constraint job_application_note_len check(cover_note is null or char_length(cover_note)<=4000),
  constraint job_application_status check(status in ('submitted','reviewing','shortlisted','accepted','rejected','withdrawn'))
);

create index if not exists professional_profiles_open_city_idx on public.professional_profiles(open_to_work,city);
create index if not exists job_postings_status_created_idx on public.job_postings(status,created_at desc);
create index if not exists job_postings_company_created_idx on public.job_postings(company_id,created_at desc);
create index if not exists job_postings_category_idx on public.job_postings(category,status);
create index if not exists job_applications_job_status_idx on public.job_applications(job_id,status,created_at desc);
create index if not exists job_applications_applicant_idx on public.job_applications(applicant_id,created_at desc);

alter table public.professional_profiles enable row level security;
alter table public.job_postings enable row level security;
alter table public.job_applications enable row level security;

drop policy if exists professional_profiles_self_read on public.professional_profiles;
create policy professional_profiles_self_read on public.professional_profiles
for select to authenticated using(public.is_active_user() and user_id=auth.uid());

drop policy if exists job_postings_read on public.job_postings;
create policy job_postings_read on public.job_postings
for select to authenticated using(
  public.is_active_user() and (
    status='published'
    or public.is_admin()
    or public.is_company_member(company_id)
    or exists(select 1 from public.job_applications a where a.job_id=id and a.applicant_id=auth.uid())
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
      where j.id=job_id and public.is_company_member(j.company_id)
    )
  )
);

revoke all on public.professional_profiles,public.job_postings,public.job_applications from anon,authenticated;
grant select on public.professional_profiles,public.job_postings,public.job_applications to authenticated;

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
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'not authorized'; end if;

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

create or replace function public.create_job_posting(
  p_title text,p_category text,p_employment_type text,p_workplace_type text,p_city text,p_country text,
  p_description text,p_requirements text,p_application_deadline date
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare c uuid; v uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  if p_title is null or char_length(trim(p_title)) not between 3 and 180
     or p_category is null or char_length(trim(p_category)) not between 2 and 120
     or p_employment_type not in ('full_time','part_time','contract','internship','freelance')
     or p_workplace_type not in ('onsite','hybrid','remote')
     or char_length(coalesce(p_city,''))>100
     or p_country is null or char_length(trim(p_country)) not between 2 and 100
     or p_description is null or char_length(trim(p_description)) not between 20 and 10000
     or char_length(coalesce(p_requirements,''))>8000
     or (p_application_deadline is not null and p_application_deadline<current_date)
  then raise exception 'invalid job posting'; end if;

  insert into public.job_postings(
    company_id,created_by,title,category,employment_type,workplace_type,city,country,description,requirements,application_deadline
  ) values(
    c,auth.uid(),trim(p_title),trim(p_category),p_employment_type,p_workplace_type,
    nullif(trim(coalesce(p_city,'')),''),trim(p_country),trim(p_description),
    nullif(trim(coalesce(p_requirements,'')),''),p_application_deadline
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_job_created','job_posting',v,jsonb_build_object('company_id',c));

  return v;
end $$;

create or replace function public.submit_job_application(p_job uuid,p_cover_note text)
returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare j public.job_postings; v uuid; existing_status text;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='professional' and is_active)
  then raise exception 'professional account required'; end if;
  if not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'professional profile required'; end if;
  if char_length(coalesce(p_cover_note,''))>4000 then raise exception 'application note too long'; end if;

  select * into j from public.job_postings where id=p_job for update;
  if j.id is null or j.status<>'published' or (j.application_deadline is not null and j.application_deadline<current_date)
  then raise exception 'job not available'; end if;

  select status into existing_status from public.job_applications where job_id=p_job and applicant_id=auth.uid();
  if existing_status is not null and existing_status<>'withdrawn'
  then raise exception 'application already exists'; end if;

  insert into public.job_applications(job_id,applicant_id,cover_note,status)
  values(p_job,auth.uid(),nullif(trim(coalesce(p_cover_note,'')),''),'submitted')
  on conflict(job_id,applicant_id) do update
  set cover_note=excluded.cover_note,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'work_application','Yeni iş başvurusu','WEONDU Work ilanınıza yeni bir başvuru geldi.','job_posting',p_job
  from public.company_members cm where cm.company_id=j.company_id and cm.user_id<>auth.uid();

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
begin
  update public.job_applications
  set status='withdrawn',updated_at=clock_timestamp()
  where id=p_application and applicant_id=auth.uid() and status in ('submitted','reviewing','shortlisted');
  if not found then raise exception 'application cannot be withdrawn'; end if;
end $$;

create or replace function public.set_job_application_status(p_application uuid,p_status text)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare a public.job_applications; j public.job_postings;
begin
  if p_status not in ('reviewing','shortlisted','accepted','rejected') then raise exception 'invalid status'; end if;
  select * into a from public.job_applications where id=p_application for update;
  if a.id is null or a.status='withdrawn' then raise exception 'application not available'; end if;
  select * into j from public.job_postings where id=a.job_id;
  if j.id is null or not (public.is_company_member(j.company_id) or public.is_admin())
  then raise exception 'not authorized'; end if;

  update public.job_applications set status=p_status,updated_at=clock_timestamp() where id=a.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(a.applicant_id,'work_application_status','İş başvurusu güncellendi',
    case p_status when 'reviewing' then 'Başvurunuz incelemeye alındı.'
                  when 'shortlisted' then 'Başvurunuz kısa listeye alındı.'
                  when 'accepted' then 'Başvurunuz kabul edildi.'
                  else 'Başvuru süreci sonuçlandı.' end,
    'job_posting',a.job_id);
end $$;

create or replace function public.set_job_posting_status(p_job uuid,p_status text)
returns void
language plpgsql
security definer
set search_path=public
as $$
begin
  if p_status not in ('published','closed','filled','withdrawn') then raise exception 'invalid status'; end if;
  update public.job_postings
  set status=p_status,
      published_at=case when p_status='published' then coalesce(published_at,clock_timestamp()) else published_at end,
      updated_at=clock_timestamp()
  where id=p_job and (public.is_company_member(company_id) or public.is_admin());
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.public_work_job_feed(p_limit integer default 60)
returns table(
  id uuid,company_name text,title text,category text,employment_type text,workplace_type text,
  city text,country text,application_deadline date,published_at timestamptz
)
language sql
stable
security definer
set search_path=public
as $$
  select j.id,c.name,j.title,j.category,j.employment_type,j.workplace_type,j.city,j.country,j.application_deadline,j.published_at
  from public.job_postings j
  join public.companies c on c.id=j.company_id and c.is_active
  where j.status='published' and (j.application_deadline is null or j.application_deadline>=current_date)
  order by j.published_at desc
  limit least(greatest(coalesce(p_limit,60),1),100)
$$;

create or replace function public.public_work_job_detail(p_id uuid)
returns table(
  id uuid,company_name text,title text,category text,employment_type text,workplace_type text,
  city text,country text,description text,requirements text,application_deadline date,published_at timestamptz
)
language sql
stable
security definer
set search_path=public
as $$
  select j.id,c.name,j.title,j.category,j.employment_type,j.workplace_type,j.city,j.country,
         j.description,j.requirements,j.application_deadline,j.published_at
  from public.job_postings j
  join public.companies c on c.id=j.company_id and c.is_active
  where j.id=p_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
$$;

create or replace function public.work_job_applicants(p_job uuid)
returns table(
  application_id uuid,applicant_id uuid,full_name text,headline text,city text,country text,
  skills text[],experience_years integer,cover_note text,status text,created_at timestamptz
)
language plpgsql
stable
security definer
set search_path=public
as $$
begin
  if not exists(
    select 1 from public.job_postings j
    where j.id=p_job and (public.is_company_member(j.company_id) or public.is_admin())
  ) then raise exception 'not authorized'; end if;

  return query
  select a.id,a.applicant_id,p.full_name,pp.headline,pp.city,pp.country,pp.skills,pp.experience_years,a.cover_note,a.status,a.created_at
  from public.job_applications a
  join public.profiles p on p.id=a.applicant_id
  join public.professional_profiles pp on pp.user_id=a.applicant_id
  where a.job_id=p_job
  order by a.created_at desc;
end $$;

revoke execute on function public.upsert_professional_profile(text,text,text,text,text[],integer,boolean,boolean,text,text,text) from public,anon;
grant execute on function public.upsert_professional_profile(text,text,text,text,text[],integer,boolean,boolean,text,text,text) to authenticated;

revoke execute on function public.create_job_posting(text,text,text,text,text,text,text,text,date) from public,anon;
grant execute on function public.create_job_posting(text,text,text,text,text,text,text,text,date) to authenticated;

revoke execute on function public.submit_job_application(uuid,text),public.withdraw_job_application(uuid),
  public.set_job_application_status(uuid,text),public.set_job_posting_status(uuid,text) from public,anon;
grant execute on function public.submit_job_application(uuid,text),public.withdraw_job_application(uuid),
  public.set_job_application_status(uuid,text),public.set_job_posting_status(uuid,text) to authenticated;

revoke execute on function public.public_work_job_feed(integer),public.public_work_job_detail(uuid) from public;
grant execute on function public.public_work_job_feed(integer),public.public_work_job_detail(uuid) to anon,authenticated;

revoke execute on function public.work_job_applicants(uuid) from public,anon;
grant execute on function public.work_job_applicants(uuid) to authenticated;

commit;
