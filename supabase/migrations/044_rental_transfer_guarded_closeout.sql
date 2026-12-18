-- WEONDU Kirala / Devir — active module status and guarded transaction closeout
begin;

update public.weondu_modules
set status='active'
where code in ('rental','transfer');

create or replace function public.ensure_transaction_room(p_operation uuid)
returns void
language plpgsql security definer
set search_path=public
as $function$
declare o public.core_operations; cp uuid; room_status text;
begin
  select * into o from public.core_operations where id=p_operation;
  if o.id is null then return; end if;

  if o.module_code='market' then
    select r.company_id into cp
    from public.market_responses r
    where r.post_id=o.id and r.status='accepted'
    order by r.updated_at desc limit 1;
  elsif o.module_code='rental' then
    select sp.company_id into cp
    from public.rental_requests rr
    join public.service_providers sp on sp.id=rr.accepted_provider_id
    where rr.id=o.id and rr.accepted_provider_id is not null;
  elsif o.module_code='transfer' then
    select x.buyer_company_id into cp
    from public.transfer_offers x
    where x.listing_id=o.id and x.status='accepted'
    order by x.updated_at desc limit 1;
  elsif o.module_code='service' then
    select sp.company_id into cp
    from public.repair_requests rr
    join public.service_providers sp on sp.id=rr.accepted_provider_id
    where rr.id=o.id and rr.accepted_provider_id is not null;
  else
    return;
  end if;

  if cp is null or cp=o.company_id then return; end if;

  room_status:=case
    when o.status='completed' then 'completed'
    when o.status in ('cancelled','withdrawn') then 'cancelled'
    else 'open'
  end;

  insert into public.transaction_rooms(operation_id,module_code,owner_company_id,counterparty_company_id,status,opened_at,closed_at,updated_at)
  values(
    o.id,o.module_code,o.company_id,cp,room_status,clock_timestamp(),
    case when room_status='open' then null else clock_timestamp() end,clock_timestamp()
  )
  on conflict(operation_id) do update set
    counterparty_company_id=excluded.counterparty_company_id,
    status=excluded.status,
    closed_at=case when excluded.status='open' then null else coalesce(public.transaction_rooms.closed_at,clock_timestamp()) end,
    updated_at=clock_timestamp();

  insert into public.transaction_room_steps(operation_id,step_code,title,sort_order,owner_confirmed_at,counterparty_confirmed_at)
  values
    (o.id,'offer_accepted','Teklif / eşleşme kabul edildi',10,clock_timestamp(),clock_timestamp()),
    (o.id,'documents_ready','Gerekli belgeler paylaşıldı',20,null,null),
    (o.id,'delivery_or_work','Teslim / hizmet / iş aşaması tamamlandı',30,null,null),
    (o.id,'completion_ready','İşlem kapanışa hazır',40,null,null)
  on conflict(operation_id,step_code) do nothing;
end $function$;

revoke execute on function public.ensure_transaction_room(uuid) from public,anon,authenticated;

alter table public.rental_requests
  drop constraint if exists rental_requests_status_check;

alter table public.rental_requests
  add constraint rental_requests_status_check
  check(status in ('open','offered','accepted','delivered','returned','completed','cancelled'));

create or replace function public.complete_rental_request(p_request uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.rental_requests;
  room public.transaction_rooms;
  incomplete_count integer;
begin
  select * into r from public.rental_requests where id=p_request for update;
  if r.id is null
     or r.status<>'returned'
     or not (public.is_admin() or public.is_company_member(r.company_id))
  then
    raise exception 'rental cannot be completed';
  end if;

  select * into room from public.transaction_rooms where operation_id=p_request for update;
  if room.operation_id is null or room.status<>'open'
  then
    raise exception 'open transaction room required';
  end if;

  select count(*)::integer into incomplete_count
  from public.transaction_room_steps s
  where s.operation_id=p_request
    and s.step_code in ('documents_ready','delivery_or_work','completion_ready')
    and (s.owner_confirmed_at is null or s.counterparty_confirmed_at is null);

  if incomplete_count<>0
  then
    raise exception 'transaction room checklist is not complete';
  end if;

  update public.rental_requests
  set status='completed'
  where id=p_request;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'rental_completed','Kiralama işlemi tamamlandı',
    'WEONDU Kirala işlem odası kontrol listesi karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_request
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'rental_transaction_completed','transaction_room',p_request,
    jsonb_build_object(
      'owner_company_id',room.owner_company_id,
      'counterparty_company_id',room.counterparty_company_id
    )
  );
end $$;

create or replace function public.complete_transfer_listing(p_listing uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  l public.transfer_listings;
  room public.transaction_rooms;
  incomplete_count integer;
begin
  select * into l from public.transfer_listings where id=p_listing for update;
  if l.id is null
     or l.status<>'offer_accepted'
     or not (public.is_admin() or public.is_company_member(l.company_id))
  then
    raise exception 'listing cannot be completed';
  end if;

  select * into room from public.transaction_rooms where operation_id=p_listing for update;
  if room.operation_id is null or room.status<>'open'
  then
    raise exception 'open transaction room required';
  end if;

  select count(*)::integer into incomplete_count
  from public.transaction_room_steps s
  where s.operation_id=p_listing
    and s.step_code in ('documents_ready','delivery_or_work','completion_ready')
    and (s.owner_confirmed_at is null or s.counterparty_confirmed_at is null);

  if incomplete_count<>0
  then
    raise exception 'transaction room checklist is not complete';
  end if;

  update public.transfer_listings
  set status='completed'
  where id=p_listing;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'transfer_completed','Devir işlemi tamamlandı',
    'WEONDU Devir işlem odası kontrol listesi karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_listing
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'transfer_transaction_completed','transaction_room',p_listing,
    jsonb_build_object(
      'owner_company_id',room.owner_company_id,
      'counterparty_company_id',room.counterparty_company_id
    )
  );
end $$;

revoke execute on function public.complete_rental_request(uuid) from public,anon;
grant execute on function public.complete_rental_request(uuid) to authenticated;

revoke execute on function public.complete_transfer_listing(uuid) from public,anon;
grant execute on function public.complete_transfer_listing(uuid) to authenticated;

commit;
