begin;

create table if not exists public.admin_message_threads(
  id uuid primary key default gen_random_uuid(),
  opened_by uuid not null references public.profiles(id) on delete cascade,
  company_id uuid references public.companies(id) on delete cascade,
  subject text not null check(char_length(subject) between 3 and 180),
  status text not null default 'open' check(status in ('open','closed')),
  last_user_message_at timestamptz not null default now(),
  last_admin_message_at timestamptz,
  last_user_read_at timestamptz not null default now(),
  last_admin_read_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.admin_message_entries(
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.admin_message_threads(id) on delete cascade,
  sender_user_id uuid not null references public.profiles(id) on delete cascade,
  sender_side text not null check(sender_side in ('user','admin')),
  body text not null check(char_length(body) between 1 and 8000),
  created_at timestamptz not null default now()
);

create index if not exists admin_message_threads_updated_idx
  on public.admin_message_threads(updated_at desc);
create index if not exists admin_message_threads_company_idx
  on public.admin_message_threads(company_id,updated_at desc);
create index if not exists admin_message_entries_thread_idx
  on public.admin_message_entries(thread_id,created_at);

alter table public.admin_message_threads enable row level security;
alter table public.admin_message_entries enable row level security;

revoke all on public.admin_message_threads,public.admin_message_entries from anon,authenticated;
grant select on public.admin_message_threads,public.admin_message_entries to authenticated;

drop policy if exists admin_message_threads_read on public.admin_message_threads;
create policy admin_message_threads_read on public.admin_message_threads
for select to authenticated using(
  public.is_admin()
  or opened_by=auth.uid()
  or (company_id is not null and public.is_company_member(company_id))
);

drop policy if exists admin_message_entries_read on public.admin_message_entries;
create policy admin_message_entries_read on public.admin_message_entries
for select to authenticated using(
  exists(
    select 1 from public.admin_message_threads t
    where t.id=thread_id
      and (
        public.is_admin()
        or t.opened_by=auth.uid()
        or (t.company_id is not null and public.is_company_member(t.company_id))
      )
  )
);

create or replace function public.open_admin_message_thread(
  p_subject text,
  p_body text,
  p_company uuid default null
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  thread_id uuid;
  admin_row record;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_subject,''))) not between 3 and 180
     or char_length(trim(coalesce(p_body,''))) not between 1 and 8000
  then raise exception 'invalid message'; end if;
  if p_company is not null and not public.is_company_member(p_company)
  then raise exception 'company access required'; end if;

  insert into public.admin_message_threads(opened_by,company_id,subject,last_user_message_at,last_user_read_at)
  values(auth.uid(),p_company,trim(p_subject),clock_timestamp(),clock_timestamp())
  returning id into thread_id;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(thread_id,auth.uid(),'user',trim(p_body));

  for admin_row in
    select id from public.profiles where role='admin' and is_active
  loop
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(admin_row.id,'admin_message','Yeni yönetim mesajı',trim(p_subject),'admin_message_thread',thread_id);
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'admin_message_thread_opened','admin_message_thread',thread_id,
    jsonb_build_object('company_id',p_company,'subject',trim(p_subject)));

  return thread_id;
end $$;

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
  if t.id is null or (
    t.opened_by<>auth.uid()
    and (t.company_id is null or not public.is_company_member(t.company_id))
  ) then raise exception 'not authorized'; end if;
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

create or replace function public.admin_reply_message_thread(
  p_thread uuid,
  p_body text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  t public.admin_message_threads;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000
  then raise exception 'invalid message'; end if;

  select * into t from public.admin_message_threads where id=p_thread for update;
  if t.id is null then raise exception 'thread not found'; end if;

  insert into public.admin_message_entries(thread_id,sender_user_id,sender_side,body)
  values(p_thread,auth.uid(),'admin',trim(p_body));

  update public.admin_message_threads
  set status='open',
      last_admin_message_at=clock_timestamp(),
      last_admin_read_at=clock_timestamp(),
      updated_at=clock_timestamp()
  where id=p_thread;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(t.opened_by,'admin_message_reply','WEONDU Yönetiminden mesaj',t.subject,'admin_message_thread',p_thread);

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'admin_message_replied','admin_message_thread',p_thread,jsonb_build_object('opened_by',t.opened_by,'company_id',t.company_id));
end $$;

create or replace function public.admin_set_message_thread_status(
  p_thread uuid,
  p_status text
) returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('open','closed') then raise exception 'invalid status'; end if;

  update public.admin_message_threads
  set status=p_status,last_admin_read_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=p_thread;
  if not found then raise exception 'thread not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'admin_message_status_changed','admin_message_thread',p_thread,jsonb_build_object('status',p_status));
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
  elsif t.opened_by=auth.uid() or (t.company_id is not null and public.is_company_member(t.company_id)) then
    update public.admin_message_threads set last_user_read_at=clock_timestamp() where id=p_thread;
  else
    raise exception 'not authorized';
  end if;
end $$;

revoke execute on function
  public.open_admin_message_thread(text,text,uuid),
  public.reply_admin_message_thread(uuid,text),
  public.admin_reply_message_thread(uuid,text),
  public.admin_set_message_thread_status(uuid,text),
  public.mark_admin_message_thread_read(uuid)
from public,anon,authenticated;

grant execute on function
  public.open_admin_message_thread(text,text,uuid),
  public.reply_admin_message_thread(uuid,text),
  public.admin_reply_message_thread(uuid,text),
  public.admin_set_message_thread_status(uuid,text),
  public.mark_admin_message_thread_read(uuid)
to authenticated;

commit;
