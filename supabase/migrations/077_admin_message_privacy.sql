begin;

drop policy if exists admin_message_threads_read on public.admin_message_threads;
create policy admin_message_threads_read on public.admin_message_threads
for select to authenticated using(
  public.is_admin() or opened_by=auth.uid()
);

drop policy if exists admin_message_entries_read on public.admin_message_entries;
create policy admin_message_entries_read on public.admin_message_entries
for select to authenticated using(
  exists(
    select 1 from public.admin_message_threads t
    where t.id=thread_id
      and (public.is_admin() or t.opened_by=auth.uid())
  )
);

create or replace function public.reply_admin_message_thread(
  p_thread uuid,
  p_body text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  t public.admin_message_threads;
  admin_row record;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000
  then raise exception 'invalid message'; end if;

  select * into t from public.admin_message_threads where id=p_thread for update;
  if t.id is null or t.opened_by<>auth.uid() then
    raise exception 'not authorized';
  end if;
  if t.status='closed' then raise exception 'thread closed'; end if;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(p_thread,auth.uid(),'user',trim(p_body));

  update public.admin_message_threads
  set last_user_message_at=clock_timestamp(),
      last_user_read_at=clock_timestamp(),
      updated_at=clock_timestamp()
  where id=p_thread;

  for admin_row in
    select id from public.profiles where role='admin' and is_active
  loop
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(admin_row.id,'admin_message','Yönetim mesajına yeni yanıt',t.subject,'admin_message_thread',p_thread);
  end loop;
end $$;

create or replace function public.mark_admin_message_thread_read(p_thread uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare t public.admin_message_threads;
begin
  select * into t from public.admin_message_threads where id=p_thread;
  if t.id is null then raise exception 'thread not found'; end if;

  if public.is_admin() then
    update public.admin_message_threads set last_admin_read_at=clock_timestamp() where id=p_thread;
  elsif t.opened_by=auth.uid() then
    update public.admin_message_threads set last_user_read_at=clock_timestamp() where id=p_thread;
  else
    raise exception 'not authorized';
  end if;
end $$;

revoke execute on function public.reply_admin_message_thread(uuid,text),
  public.mark_admin_message_thread_read(uuid)
from public,anon,authenticated;
grant execute on function public.reply_admin_message_thread(uuid,text),
  public.mark_admin_message_thread_read(uuid)
to authenticated;

commit;
