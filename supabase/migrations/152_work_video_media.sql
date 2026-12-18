begin;

alter table public.job_postings add column if not exists intro_video_path text;
alter table public.job_applications add column if not exists intro_video_path text;

alter table public.job_postings drop constraint if exists job_postings_intro_video_path_len;
alter table public.job_postings add constraint job_postings_intro_video_path_len
  check(intro_video_path is null or char_length(intro_video_path)<=700);

alter table public.job_applications drop constraint if exists job_applications_intro_video_path_len;
alter table public.job_applications add constraint job_applications_intro_video_path_len
  check(intro_video_path is null or char_length(intro_video_path)<=700);

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('work-job-media','work-job-media',true,52428800,array['video/mp4']::text[])
on conflict(id) do update set public=true,file_size_limit=52428800,allowed_mime_types=array['video/mp4']::text[];

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('work-application-media','work-application-media',false,52428800,array['video/mp4']::text[])
on conflict(id) do update set public=false,file_size_limit=52428800,allowed_mime_types=array['video/mp4']::text[];

drop policy if exists work_job_media_insert on storage.objects;
create policy work_job_media_insert on storage.objects for insert to authenticated
with check(bucket_id='work-job-media' and (storage.foldername(name))[1]=(select auth.uid())::text and owner_id=(select auth.uid())::text);

drop policy if exists work_job_media_delete on storage.objects;
create policy work_job_media_delete on storage.objects for delete to authenticated
using(bucket_id='work-job-media' and (storage.foldername(name))[1]=(select auth.uid())::text and owner_id=(select auth.uid())::text);

drop policy if exists work_application_media_insert on storage.objects;
create policy work_application_media_insert on storage.objects for insert to authenticated
with check(bucket_id='work-application-media' and (storage.foldername(name))[1]=(select auth.uid())::text and owner_id=(select auth.uid())::text);

drop policy if exists work_application_media_delete on storage.objects;
create policy work_application_media_delete on storage.objects for delete to authenticated
using(bucket_id='work-application-media' and (storage.foldername(name))[1]=(select auth.uid())::text and owner_id=(select auth.uid())::text);

drop policy if exists work_application_media_select on storage.objects;
create policy work_application_media_select on storage.objects for select to authenticated
using(
  bucket_id='work-application-media'
  and (
    (storage.foldername(name))[1]=(select auth.uid())::text
    or public.is_admin()
    or exists(
      select 1
      from public.job_applications a
      join public.job_postings j on j.id=a.job_id
      where a.intro_video_path=storage.objects.name
        and j.company_id=public.current_company_id()
        and public.current_company_has_permission('work.applicant_view')
    )
  )
);

create or replace function public.create_job_posting_v3(
  p_title text,p_category text,p_employment_type text,p_workplace_type text,p_city text,p_country text,
  p_description text,p_requirements text,p_application_deadline date,p_required_skills text[],
  p_minimum_experience_years integer,p_intro_video_path text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; v uuid; skills text[];
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('work.job_publish')
  then raise exception 'work.job_publish permission required'; end if;

  skills:=coalesce(array(select distinct trim(s) from unnest(coalesce(p_required_skills,'{}'::text[])) s where trim(s)<>'' limit 20),'{}'::text[]);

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

  if nullif(trim(coalesce(p_intro_video_path,'')),'') is not null then
    if split_part(p_intro_video_path,'/',1)<>auth.uid()::text
       or not exists(select 1 from storage.objects o where o.bucket_id='work-job-media' and o.name=p_intro_video_path and o.owner_id=auth.uid()::text)
    then raise exception 'invalid job video'; end if;
  end if;

  insert into public.job_postings(
    company_id,created_by,title,category,employment_type,workplace_type,city,country,
    description,requirements,application_deadline,required_skills,minimum_experience_years,intro_video_path
  ) values(
    c,auth.uid(),trim(p_title),trim(p_category),p_employment_type,p_workplace_type,
    nullif(trim(coalesce(p_city,'')),''),trim(p_country),trim(p_description),
    nullif(trim(coalesce(p_requirements,'')),''),p_application_deadline,skills,p_minimum_experience_years,
    nullif(trim(coalesce(p_intro_video_path,'')),'')
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_job_created','job_posting',v,jsonb_build_object(
    'company_id',c,'required_skills',skills,'minimum_experience_years',p_minimum_experience_years,
    'has_intro_video',nullif(trim(coalesce(p_intro_video_path,'')),'') is not null
  ));
  return v;
end $$;

create or replace function public.submit_job_application_v2(p_job uuid,p_cover_note text,p_intro_video_path text)
returns uuid
language plpgsql security definer set search_path=public
as $$
declare j public.job_postings; v uuid; existing public.job_applications; member_row record;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active and role<>'admin')
  then raise exception 'active user account required'; end if;
  if not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'professional profile required'; end if;
  if char_length(coalesce(p_cover_note,''))>4000 then raise exception 'application note too long'; end if;

  if nullif(trim(coalesce(p_intro_video_path,'')),'') is not null then
    if split_part(p_intro_video_path,'/',1)<>auth.uid()::text
       or not exists(select 1 from storage.objects o where o.bucket_id='work-application-media' and o.name=p_intro_video_path and o.owner_id=auth.uid()::text)
    then raise exception 'invalid application video'; end if;
  end if;

  select * into j from public.job_postings where id=p_job for update;
  if j.id is null or j.status<>'published' or (j.application_deadline is not null and j.application_deadline<current_date)
  then raise exception 'job not available'; end if;

  select * into existing from public.job_applications where job_id=p_job and applicant_id=auth.uid() for update;
  if existing.id is not null and existing.status<>'withdrawn' then raise exception 'application already exists'; end if;

  insert into public.job_applications(job_id,applicant_id,cover_note,intro_video_path,status)
  values(p_job,auth.uid(),nullif(trim(coalesce(p_cover_note,'')),''),nullif(trim(coalesce(p_intro_video_path,'')),''),'submitted')
  on conflict(job_id,applicant_id) do update
  set cover_note=excluded.cover_note,intro_video_path=excluded.intro_video_path,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status,created_at)
  values(v,p_job,auth.uid(),case when existing.id is null then null else existing.status end,'submitted',clock_timestamp());

  for member_row in
    select cm.user_id from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=j.company_id and cm.user_id<>auth.uid()
      and public.company_user_has_permission(j.company_id,cm.user_id,'work.applicant_view')
  loop
    perform public.enqueue_internal_system_job(
      'notification.create',
      jsonb_build_object('user_id',member_row.user_id,'type','work_application','title','Yeni iş başvurusu',
        'body','WEONDU Work ilanınıza yeni bir başvuru geldi.','entity_type','job_posting','entity_id',p_job),
      'work-application:'||v::text||':'||member_row.user_id::text,auth.uid(),j.company_id,5
    );
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_submitted','job_application',v,jsonb_build_object(
    'job_id',p_job,'notification_mode','queued',
    'has_intro_video',nullif(trim(coalesce(p_intro_video_path,'')),'') is not null
  ));
  return v;
end $$;

create or replace function public.execute_work_application_with_video(
  p_operation_key text,p_job uuid,p_cover_note text,p_intro_video_path text
) returns jsonb
language plpgsql security definer set search_path=public
as $$
declare actor_id uuid:=auth.uid(); company_value uuid; payload_value jsonb; payload_hash_value text;
  existing public.critical_operation_receipts; application_id uuid; result_value jsonb;
begin
  if actor_id is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if char_length(trim(coalesce(p_operation_key,''))) not between 16 and 120 then raise exception 'invalid operation key'; end if;

  payload_value:=jsonb_build_object('job_id',p_job,'cover_note',coalesce(p_cover_note,''),'intro_video_path',coalesce(p_intro_video_path,''));
  payload_hash_value:=encode(digest(payload_value::text,'sha256'),'hex');
  company_value:=public.current_company_id();

  perform pg_advisory_xact_lock(hashtextextended(actor_id::text||':work.apply:'||trim(p_operation_key),0));

  select * into existing from public.critical_operation_receipts r
  where r.actor_user_id=actor_id and r.operation_type='work.apply' and r.operation_key=trim(p_operation_key) for update;

  if existing.id is not null then
    if existing.payload_hash<>payload_hash_value then raise exception 'operation key reused with different payload'; end if;
    if existing.status='completed' then return existing.result; end if;
  else
    insert into public.critical_operation_receipts(actor_user_id,company_id,operation_type,operation_key,payload_hash,status)
    values(actor_id,company_value,'work.apply',trim(p_operation_key),payload_hash_value,'processing')
    returning * into existing;
  end if;

  application_id:=public.submit_job_application_v2(p_job,p_cover_note,nullif(trim(coalesce(p_intro_video_path,'')),''));
  result_value:=jsonb_build_object('application_id',application_id,'job_id',p_job);

  update public.critical_operation_receipts r
  set status='completed',result=result_value,completed_at=clock_timestamp()
  where r.id=existing.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(actor_id,'critical_operation_completed','critical_operation',existing.id,
    jsonb_build_object('operation_type','work.apply','operation_key',trim(p_operation_key),'company_id',company_value));
  return result_value;
end $$;

drop function if exists public.public_work_job_detail_v2(uuid);
create function public.public_work_job_detail_v2(p_id uuid)
returns table(
  id uuid,company_name text,title text,category text,employment_type text,workplace_type text,
  city text,country text,description text,requirements text,required_skills text[],
  minimum_experience_years integer,application_deadline date,published_at timestamptz,intro_video_path text
)
language sql stable security definer set search_path=public
as $$
  select j.id,c.name,j.title,j.category,j.employment_type,j.workplace_type,j.city,j.country,
         j.description,j.requirements,j.required_skills,j.minimum_experience_years,
         j.application_deadline,j.published_at,j.intro_video_path
  from public.job_postings j
  join public.companies c on c.id=j.company_id and c.is_active
  where j.id=p_id and j.status='published'
    and (j.application_deadline is null or j.application_deadline>=current_date)
$$;

drop function if exists public.work_job_applicant_comparison(uuid);
create function public.work_job_applicant_comparison(p_job uuid)
returns table(
  application_id uuid,applicant_id uuid,full_name text,headline text,city text,country text,
  skills text[],experience_years integer,cover_note text,intro_video_path text,status text,created_at timestamptz,
  matched_skills text[],missing_skills text[],required_skill_count integer,matched_skill_count integer,
  skill_match_percent integer,minimum_experience_years integer,experience_ok boolean,location_signal boolean
)
language plpgsql stable security definer set search_path=public
as $$
declare j public.job_postings; c uuid;
begin
  select * into j from public.job_postings where id=p_job;
  if j.id is null then raise exception 'job not available'; end if;

  c:=public.current_company_id();
  if not public.is_admin() and (
    c is null or c<>j.company_id or not public.current_company_has_permission('work.applicant_view')
  ) then raise exception 'work.applicant_view permission required'; end if;

  return query
  select a.id,a.applicant_id,p.full_name,pp.headline,pp.city,pp.country,pp.skills,pp.experience_years,
    a.cover_note,a.intro_video_path,a.status,a.created_at,
    coalesce(m.matches,'{}'::text[]),coalesce(m.missing,'{}'::text[]),
    cardinality(coalesce(j.required_skills,'{}'::text[])),cardinality(coalesce(m.matches,'{}'::text[])),
    case when cardinality(coalesce(j.required_skills,'{}'::text[]))=0 then 100
      else round(100.0*cardinality(coalesce(m.matches,'{}'::text[]))/cardinality(j.required_skills))::integer end,
    j.minimum_experience_years,
    case when j.minimum_experience_years is null then true when pp.experience_years is null then false
      else pp.experience_years>=j.minimum_experience_years end,
    case when j.workplace_type='remote' then true when j.city is null then true when pp.city is null then false
      else lower(trim(pp.city))=lower(trim(j.city)) end
  from public.job_applications a
  join public.profiles p on p.id=a.applicant_id
  join public.professional_profiles pp on pp.user_id=a.applicant_id
  left join lateral (
    select coalesce(array_agg(req order by req) filter(where has_skill),'{}'::text[]) matches,
      coalesce(array_agg(req order by req) filter(where not has_skill),'{}'::text[]) missing
    from (
      select req,exists(select 1 from unnest(coalesce(pp.skills,'{}'::text[])) s where lower(trim(s))=lower(trim(req))) has_skill
      from unnest(coalesce(j.required_skills,'{}'::text[])) req
    ) z
  ) m on true
  where a.job_id=p_job
  order by a.created_at asc;
end $$;

revoke execute on function public.create_job_posting_v3(text,text,text,text,text,text,text,text,date,text[],integer,text),
  public.submit_job_application_v2(uuid,text,text),public.execute_work_application_with_video(text,uuid,text,text)
from public,anon,authenticated;

grant execute on function public.create_job_posting_v3(text,text,text,text,text,text,text,text,date,text[],integer,text),
  public.submit_job_application_v2(uuid,text,text),public.execute_work_application_with_video(text,uuid,text,text)
to authenticated;

revoke execute on function public.public_work_job_detail_v2(uuid) from public;
grant execute on function public.public_work_job_detail_v2(uuid) to anon,authenticated;
revoke execute on function public.work_job_applicant_comparison(uuid) from public,anon;
grant execute on function public.work_job_applicant_comparison(uuid) to authenticated;

commit;
