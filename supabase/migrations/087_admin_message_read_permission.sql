begin;

create or replace function public.mark_admin_message_thread_read(p_thread uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare t public.admin_message_threads;
begin
  select * into t from public.admin_message_threads where id=p_thread;
  if t.id is null then raise exception 'thread not found'; end if;

  if public.platform_has_permission('messages.view') then
    update public.admin_message_threads
    set last_admin_read_at=clock_timestamp(), updated_at=clock_timestamp()
    where id=p_thread;
  elsif t.opened_by=auth.uid() then
    update public.admin_message_threads
    set last_user_read_at=clock_timestamp(), updated_at=clock_timestamp()
    where id=p_thread;
  else
    raise exception 'not authorized';
  end if;
end $$;

revoke execute on function public.mark_admin_message_thread_read(uuid) from public,anon;
grant execute on function public.mark_admin_message_thread_read(uuid) to authenticated;

commit;
