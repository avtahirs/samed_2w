begin;

create or replace function public.admin_reply_message_thread(p_thread uuid,p_body text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  t public.admin_message_threads;
  entry_id uuid;
begin
  if not public.platform_has_permission('messages.reply') then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000 then raise exception 'invalid message'; end if;

  select * into t from public.admin_message_threads where id=p_thread for update;
  if t.id is null then raise exception 'thread not found'; end if;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(p_thread,auth.uid(),'admin',trim(p_body))
  returning id into entry_id;

  update public.admin_message_threads
  set status='open',last_admin_message_at=clock_timestamp(),
      last_admin_read_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=p_thread;

  perform public.enqueue_internal_system_job(
    'notification.create',
    jsonb_build_object(
      'user_id',t.opened_by,
      'type','admin_message_reply',
      'title','WEONDU Yönetiminden mesaj',
      'body',t.subject,
      'entity_type','admin_message_thread',
      'entity_id',p_thread
    ),
    'admin-message-reply:'||entry_id::text||':'||t.opened_by::text,
    auth.uid(),t.company_id,5
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'admin_message_replied','admin_message_thread',p_thread,
    jsonb_build_object('opened_by',t.opened_by,'company_id',t.company_id,'notification_mode','queued'));
end $$;

commit;
