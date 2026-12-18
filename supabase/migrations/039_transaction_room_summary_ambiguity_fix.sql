-- Fix PL/pgSQL output-column ambiguity in transaction room summary
begin;

create or replace function public.transaction_room_summary(p_operation uuid)
returns table(
  operation_id uuid,module_code text,operation_status text,room_status text,
  owner_company_id uuid,owner_company_name text,counterparty_company_id uuid,counterparty_company_name text,
  subject text,amount_min numeric,amount_max numeric,currency text,lead_time_days integer
)
language plpgsql stable security definer
set search_path=public
as $$
declare r public.transaction_rooms%rowtype;
begin
  select tr.* into r
  from public.transaction_rooms tr
  where tr.operation_id=p_operation;

  if r.operation_id is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  if r.module_code='market' then
    return query
    select o.id,o.module_code,o.status,r.status,
      r.owner_company_id,oc.name,r.counterparty_company_id,cc.name,
      mp.title,mt.amount,mt.amount,mt.currency,mt.lead_time_days
    from public.core_operations o
    join public.market_posts mp on mp.id=o.id
    join public.market_accepted_terms mt on mt.post_id=mp.id
    join public.companies oc on oc.id=r.owner_company_id
    join public.companies cc on cc.id=r.counterparty_company_id
    where o.id=p_operation limit 1;
  elsif r.module_code='rental' then
    return query
    select o.id,o.module_code,o.status,r.status,
      r.owner_company_id,oc.name,r.counterparty_company_id,cc.name,
      rr.item_name,ro.daily_rate,ro.daily_rate,'TRY'::text,ro.delivery_hours
    from public.core_operations o
    join public.rental_requests rr on rr.id=o.id
    join public.rental_offers ro on ro.request_id=rr.id and ro.status='accepted'
    join public.companies oc on oc.id=r.owner_company_id
    join public.companies cc on cc.id=r.counterparty_company_id
    where o.id=p_operation limit 1;
  elsif r.module_code='transfer' then
    return query
    select o.id,o.module_code,o.status,r.status,
      r.owner_company_id,oc.name,r.counterparty_company_id,cc.name,
      tl.title,coalesce(x.amount,tl.asking_price),coalesce(x.amount,tl.asking_price),
      coalesce(x.currency,tl.currency),null::integer
    from public.core_operations o
    join public.transfer_listings tl on tl.id=o.id
    join public.transfer_offers x on x.listing_id=tl.id and x.status='accepted'
    join public.companies oc on oc.id=r.owner_company_id
    join public.companies cc on cc.id=r.counterparty_company_id
    where o.id=p_operation limit 1;
  else
    return query
    select o.id,o.module_code,o.status,r.status,
      r.owner_company_id,oc.name,r.counterparty_company_id,cc.name,
      left(rr.description,180),q.estimate_min,q.estimate_max,'TRY'::text,q.turnaround_hours
    from public.core_operations o
    join public.repair_requests rr on rr.id=o.id
    join public.quotes q on q.request_id=rr.id and q.status='accepted'
    join public.companies oc on oc.id=r.owner_company_id
    join public.companies cc on cc.id=r.counterparty_company_id
    where o.id=p_operation limit 1;
  end if;
end $$;

revoke execute on function public.transaction_room_summary(uuid) from public,anon;
grant execute on function public.transaction_room_summary(uuid) to authenticated;

commit;
