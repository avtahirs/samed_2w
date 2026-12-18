begin;

create or replace function public.open_admin_message_thread(
  p_subject text,p_body text,p_company uuid default null
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  thread_id uuid;
  entry_id uuid;
  admin_row record;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_subject,''))) not between 3 and 180
     or char_length(trim(coalesce(p_body,''))) not between 1 and 8000
  then raise exception 'invalid message'; end if;
  if p_company is not null and not public.is_company_member(p_company)
  then raise exception 'company access required'; end if;

  insert into public.admin_message_threads(
    opened_by,company_id,subject,last_user_message_at,last_user_read_at
  ) values(
    auth.uid(),p_company,trim(p_subject),clock_timestamp(),clock_timestamp()
  ) returning id into thread_id;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(thread_id,auth.uid(),'user',trim(p_body))
  returning id into entry_id;

  for admin_row in select id from public.profiles where role='admin' and is_active
  loop
    perform public.enqueue_internal_system_job(
      'notification.create',
      jsonb_build_object(
        'user_id',admin_row.id,'type','admin_message','title','Yeni yönetim mesajı',
        'body',trim(p_subject),'entity_type','admin_message_thread','entity_id',thread_id
      ),
      'admin-message:'||entry_id::text||':'||admin_row.id::text,
      auth.uid(),p_company,5
    );
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'admin_message_thread_opened','admin_message_thread',thread_id,
    jsonb_build_object('company_id',p_company,'subject',trim(p_subject),'notification_mode','queued'));

  return thread_id;
end $$;

create or replace function public.reply_admin_message_thread(p_thread uuid,p_body text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  t public.admin_message_threads;
  entry_id uuid;
  admin_row record;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000
  then raise exception 'invalid message'; end if;

  select * into t from public.admin_message_threads where id=p_thread for update;
  if t.id is null or t.opened_by<>auth.uid() then raise exception 'not authorized'; end if;
  if t.status='closed' then raise exception 'thread closed'; end if;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(p_thread,auth.uid(),'user',trim(p_body))
  returning id into entry_id;

  update public.admin_message_threads
  set last_user_message_at=clock_timestamp(),last_user_read_at=clock_timestamp(),
      updated_at=clock_timestamp()
  where id=p_thread;

  for admin_row in select id from public.profiles where role='admin' and is_active
  loop
    perform public.enqueue_internal_system_job(
      'notification.create',
      jsonb_build_object(
        'user_id',admin_row.id,'type','admin_message','title','Yönetim mesajına yeni yanıt',
        'body',t.subject,'entity_type','admin_message_thread','entity_id',p_thread
      ),
      'admin-message:'||entry_id::text||':'||admin_row.id::text,
      auth.uid(),t.company_id,5
    );
  end loop;
end $$;

commit;
