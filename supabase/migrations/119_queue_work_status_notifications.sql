begin;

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
     and (c is null or c<>j.company_id or not public.current_company_has_permission(required_permission))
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

  perform public.enqueue_internal_system_job(
    'notification.create',
    jsonb_build_object(
      'user_id',a.applicant_id,
      'type','work_application_status',
      'title','İş başvurusu güncellendi',
      'body',case p_status
        when 'reviewing' then 'Başvurunuz incelemeye alındı.'
        when 'shortlisted' then 'Başvurunuz kısa listeye alındı.'
        when 'accepted' then 'Başvurunuz kabul edildi.'
        else 'Başvuru süreci sonuçlandı.'
      end,
      'entity_type','job_posting',
      'entity_id',a.job_id
    ),
    'work-application-status:'||a.id::text||':'||p_status,
    auth.uid(),j.company_id,5
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'work_application_status_changed','job_application',a.id,
    jsonb_build_object(
      'job_id',a.job_id,
      'from_status',a.status,
      'to_status',p_status,
      'permission',required_permission,
      'notification_mode','queued'
    ));
end $$;

commit;
