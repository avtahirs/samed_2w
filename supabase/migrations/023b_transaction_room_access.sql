
create or replace function public.current_company_id()
returns uuid
language sql stable security definer
set search_path=public
as $$
  select cm.company_id
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  join public.companies c on c.id=cm.company_id
  where cm.user_id=auth.uid() and p.is_active and c.is_active
  order by cm.company_id
  limit 1
$$;

create or replace function public.can_access_transaction_room(p_operation uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_active_user() and exists(
    select 1
    from public.transaction_rooms r
    where r.operation_id=p_operation
      and (
        public.is_admin()
        or r.owner_company_id=public.current_company_id()
        or r.counterparty_company_id=public.current_company_id()
      )
  )
$$;

drop policy if exists transaction_rooms_read on public.transaction_rooms;
create policy transaction_rooms_read on public.transaction_rooms
for select to authenticated using(public.can_access_transaction_room(operation_id));

drop policy if exists transaction_room_notes_read on public.transaction_room_notes;
create policy transaction_room_notes_read on public.transaction_room_notes
for select to authenticated using(
  public.can_access_transaction_room(operation_id)
  and (
    layer='shared'
    or public.is_admin()
    or company_id=public.current_company_id()
  )
);

drop policy if exists transaction_room_documents_read on public.transaction_room_documents;
create policy transaction_room_documents_read on public.transaction_room_documents
for select to authenticated using(
  public.can_access_transaction_room(operation_id)
  and (
    layer='shared'
    or public.is_admin()
    or company_id=public.current_company_id()
  )
);

drop policy if exists transaction_room_steps_read on public.transaction_room_steps;
create policy transaction_room_steps_read on public.transaction_room_steps
for select to authenticated using(public.can_access_transaction_room(operation_id));

revoke all on public.transaction_rooms,public.transaction_room_notes,public.transaction_room_documents,public.transaction_room_steps from anon,authenticated;
grant select on public.transaction_rooms,public.transaction_room_notes,public.transaction_room_documents,public.transaction_room_steps to authenticated;
