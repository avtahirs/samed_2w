
create or replace function public.ensure_transaction_room(p_operation uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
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
    when o.status in ('completed','returned') then 'completed'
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
end $$;

create or replace function public.sync_transaction_room_trigger()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  perform public.ensure_transaction_room(new.id);
  return new;
end $$;

drop trigger if exists trg_market_transaction_room on public.market_posts;
create trigger trg_market_transaction_room
after insert or update of status on public.market_posts
for each row execute function public.sync_transaction_room_trigger();

drop trigger if exists trg_rental_transaction_room on public.rental_requests;
create trigger trg_rental_transaction_room
after insert or update of status,accepted_provider_id on public.rental_requests
for each row execute function public.sync_transaction_room_trigger();

drop trigger if exists trg_transfer_transaction_room on public.transfer_listings;
create trigger trg_transfer_transaction_room
after insert or update of status on public.transfer_listings
for each row execute function public.sync_transaction_room_trigger();

drop trigger if exists trg_service_transaction_room on public.repair_requests;
create trigger trg_service_transaction_room
after insert or update of status,accepted_provider_id on public.repair_requests
for each row execute function public.sync_transaction_room_trigger();

do $$
declare x record;
begin
  for x in select id from public.core_operations loop
    perform public.ensure_transaction_room(x.id);
  end loop;
end $$;

drop policy if exists operations_read on public.core_operations;
create policy operations_read on public.core_operations
for select to authenticated using(
  public.is_active_user()
  and (
    public.is_admin()
    or public.is_company_member(company_id)
    or public.can_access_transaction_room(id)
    or (module_code='service' and public.can_view_request(id))
  )
);

revoke execute on function public.ensure_transaction_room(uuid),public.sync_transaction_room_trigger() from public,anon,authenticated;
