
insert into storage.buckets(id,name,public)
values('transaction-room-docs','transaction-room-docs',false)
on conflict(id) do update set public=false;

drop policy if exists transaction_room_storage_read on storage.objects;
create policy transaction_room_storage_read on storage.objects
for select to authenticated using(
  bucket_id='transaction-room-docs'
  and public.can_access_transaction_room((storage.foldername(name))[1]::uuid)
  and (
    (storage.foldername(name))[2]='shared'
    or public.is_admin()
    or (
      (storage.foldername(name))[2]='internal'
      and (storage.foldername(name))[3]::uuid=public.current_company_id()
    )
  )
);

drop policy if exists transaction_room_storage_insert on storage.objects;
create policy transaction_room_storage_insert on storage.objects
for insert to authenticated with check(
  bucket_id='transaction-room-docs'
  and public.can_access_transaction_room((storage.foldername(name))[1]::uuid)
  and (storage.foldername(name))[2] in ('shared','internal')
  and (storage.foldername(name))[3]::uuid=public.current_company_id()
);

drop policy if exists transaction_room_storage_delete on storage.objects;
create policy transaction_room_storage_delete on storage.objects
for delete to authenticated using(
  bucket_id='transaction-room-docs'
  and public.can_access_transaction_room((storage.foldername(name))[1]::uuid)
  and (
    public.is_admin()
    or (storage.foldername(name))[3]::uuid=public.current_company_id()
  )
);

create or replace function public.add_transaction_room_note(
  p_operation uuid,p_layer text,p_entry_type text,p_body text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.can_access_transaction_room(p_operation) then raise exception 'not authorized'; end if;
  if p_layer not in ('shared','internal')
     or p_entry_type not in ('note','decision','milestone')
     or p_body is null or char_length(trim(p_body)) not between 1 and 6000
  then raise exception 'invalid room note'; end if;

  insert into public.transaction_room_notes(operation_id,company_id,created_by,layer,entry_type,body)
  values(p_operation,c,auth.uid(),p_layer,p_entry_type,trim(p_body))
  returning id into v;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_room_note_added','transaction_room',p_operation,
    jsonb_build_object('note_id',v,'layer',p_layer,'entry_type',p_entry_type));
  return v;
end $$;

create or replace function public.register_transaction_room_document(
  p_operation uuid,p_layer text,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; expected_prefix text; v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.can_access_transaction_room(p_operation) then raise exception 'not authorized'; end if;
  if p_layer not in ('shared','internal')
     or p_title is null or char_length(trim(p_title)) not between 1 and 180
     or p_file_size not between 1 and 20971520
     or char_length(coalesce(p_mime_type,'')) not between 3 and 120
  then raise exception 'invalid room document'; end if;

  expected_prefix:=p_operation::text||'/'||p_layer||'/'||c::text||'/';
  if p_storage_path is null or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
  then raise exception 'invalid storage path'; end if;

  insert into public.transaction_room_documents(operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size)
  values(p_operation,c,auth.uid(),p_layer,trim(p_title),p_storage_path,p_mime_type,p_file_size)
  returning id into v;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
  return v;
end $$;

create or replace function public.delete_transaction_room_document(p_document uuid)
returns text
language plpgsql security definer
set search_path=public
as $$
declare d public.transaction_room_documents; c uuid;
begin
  c:=public.current_company_id();
  select * into d from public.transaction_room_documents where id=p_document for update;
  if d.id is null or not public.can_access_transaction_room(d.operation_id)
     or not (public.is_admin() or d.company_id=c)
  then raise exception 'not authorized'; end if;
  delete from public.transaction_room_documents where id=d.id;
  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=d.operation_id;
  return d.storage_path;
end $$;

create or replace function public.confirm_transaction_room_step(p_operation uuid,p_step text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare r public.transaction_rooms; c uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  if r.operation_id is null or not public.can_access_transaction_room(p_operation) or p_step='offer_accepted'
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then
    update public.transaction_room_steps set owner_confirmed_at=clock_timestamp(),owner_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and step_code=p_step;
  elsif c=r.counterparty_company_id then
    update public.transaction_room_steps set counterparty_confirmed_at=clock_timestamp(),counterparty_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and step_code=p_step;
  else
    raise exception 'not authorized';
  end if;
  if not found then raise exception 'step not found'; end if;
  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.revoke_transaction_room_step(p_operation uuid,p_step text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare r public.transaction_rooms; c uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  if r.operation_id is null or not public.can_access_transaction_room(p_operation) or p_step='offer_accepted'
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then
    update public.transaction_room_steps set owner_confirmed_at=null,owner_confirmed_by=null,updated_at=clock_timestamp()
    where operation_id=p_operation and step_code=p_step;
  elsif c=r.counterparty_company_id then
    update public.transaction_room_steps set counterparty_confirmed_at=null,counterparty_confirmed_by=null,updated_at=clock_timestamp()
    where operation_id=p_operation and step_code=p_step;
  else
    raise exception 'not authorized';
  end if;
  if not found then raise exception 'step not found'; end if;
  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

revoke execute on function public.add_transaction_room_note(uuid,text,text,text),
  public.register_transaction_room_document(uuid,text,text,text,text,bigint),
  public.delete_transaction_room_document(uuid),
  public.confirm_transaction_room_step(uuid,text),
  public.revoke_transaction_room_step(uuid,text)
from public,anon;

grant execute on function public.add_transaction_room_note(uuid,text,text,text),
  public.register_transaction_room_document(uuid,text,text,text,text,bigint),
  public.delete_transaction_room_document(uuid),
  public.confirm_transaction_room_step(uuid,text),
  public.revoke_transaction_room_step(uuid,text)
to authenticated;
