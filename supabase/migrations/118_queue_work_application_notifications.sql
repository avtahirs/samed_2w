begin;

create or replace function public.submit_job_application(p_job uuid,p_cover_note text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  j public.job_postings;
  v uuid;
  existing public.job_applications;
  member_row record;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active and role<>'admin')
  then raise exception 'active user account required'; end if;
  if not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'professional profile required'; end if;
  if char_length(coalesce(p_cover_note,''))>4000 then raise exception 'application note too long'; end if;

  select * into j from public.job_postings where id=p_job for update;
  if j.id is null or j.status<>'published'
     or (j.application_deadline is not null and j.application_deadline<current_date)
  then raise exception 'job not available'; end if;

  select * into existing from public.job_applications
  where job_id=p_job and applicant_id=auth.uid() for update;

  if existing.id is not null and existing.status<>'withdrawn'
  then raise exception 'application already exists'; end if;

  insert into public.job_applications(job_id,applicant_id,cover_note,status)
  values(p_job,auth.uid(),nullif(trim(coalesce(p_cover_note,'')),''),'submitted')
  on conflict(job_id,applicant_id) do update
  set cover_note=excluded.cover_note,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  insert into public.job_application_events(application_id,job_id,actor_id,from_status,to_status,created_at)
  values(v,p_job,auth.uid(),case when existing.id is null then null else existing.status end,'submitted',clock_timestamp());

  for member_row in
    select cm.user_id
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=j.company_id
      and cm.user_id<>auth.uid()
      and public.company_user_has_permission(j.company_id,cm.user_id,'work.applicant_view')
  loop
    perform public.enqueue_internal_system_job(
      'notification.create',
      jsonb_build_object(
        'user_id',member_row.user_id,
        'type','work_application',
        'title','Yeni iş başvurusu',
        'body','WEONDU Work ilanınıza yeni bir başvuru geldi.',
        'entity_type','job_posting',
        'entity_id',p_job
      ),
      'work-application:'||v::text||':'||member_row.user_id::text,
      auth.uid(),j.company_id,5
    );
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_submitted','job_application',v,
    jsonb_build_object('job_id',p_job,'notification_mode','queued'));

  return v;
end $$;

commit;
