-- WEONDU Business — accepted terms snapshot, comparison RPC, and guarded completion
begin;

create table if not exists public.market_accepted_terms(
  post_id uuid primary key references public.market_posts(id) on delete cascade,
  response_id uuid not null unique references public.market_responses(id) on delete restrict,
  owner_company_id uuid not null references public.companies(id),
  counterparty_company_id uuid not null references public.companies(id),
  response_kind text not null check(response_kind in ('offer','interest')),
  source_phase text not null check(source_phase in ('interest','initial','bafo')),
  amount numeric(16,2),
  currency text,
  lead_time_days integer,
  note text,
  accepted_by uuid not null references public.profiles(id),
  accepted_at timestamptz not null default now(),
  constraint market_accepted_terms_distinct_parties check(owner_company_id<>counterparty_company_id),
  constraint market_accepted_terms_amount check(
    (response_kind='offer' and amount is not null and amount>0)
    or (response_kind='interest' and amount is null)
  ),
  constraint market_accepted_terms_currency check(currency is null or currency in ('TRY','USD','EUR')),
  constraint market_accepted_terms_lead check(lead_time_days is null or lead_time_days between 0 and 3650),
  constraint market_accepted_terms_note_len check(note is null or char_length(note)<=4000)
);

create index if not exists market_accepted_terms_counterparty_idx
on public.market_accepted_terms(counterparty_company_id,accepted_at desc);

alter table public.market_accepted_terms enable row level security;

drop policy if exists market_accepted_terms_read on public.market_accepted_terms;
create policy market_accepted_terms_read on public.market_accepted_terms
for select to authenticated using(
  (select public.is_active_user())
  and (
    (select public.is_admin())
    or owner_company_id=(select public.current_company_id())
    or counterparty_company_id=(select public.current_company_id())
  )
);

revoke all on public.market_accepted_terms from anon,authenticated;
grant select on public.market_accepted_terms to authenticated;

create or replace function public.accept_market_response(p_response uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
  p public.market_posts;
  rev public.market_offer_revisions;
  phase text;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' then raise exception 'response not available'; end if;

  select * into p from public.market_posts where id=r.post_id for update;
  if p.id is null or p.status<>'active' or not public.is_company_member(p.company_id)
  then raise exception 'not authorized'; end if;

  if exists(
    select 1 from public.market_bafo_requests b
    where b.response_id=r.id and b.status='requested'
  ) then
    raise exception 'BAFO requested; submit or cancel BAFO before acceptance';
  end if;

  if r.response_kind='offer' then
    select * into rev
    from public.market_offer_revisions
    where response_id=r.id
    order by round_no desc
    limit 1;
    phase:=case when rev.phase='bafo' then 'bafo' else 'initial' end;
  else
    phase:='interest';
  end if;

  insert into public.market_accepted_terms(
    post_id,response_id,owner_company_id,counterparty_company_id,response_kind,source_phase,
    amount,currency,lead_time_days,note,accepted_by,accepted_at
  ) values(
    p.id,r.id,p.company_id,r.company_id,r.response_kind,phase,
    case when r.response_kind='offer' then coalesce(rev.amount,r.amount) else null end,
    case when r.response_kind='offer' then coalesce(rev.currency,r.currency) else null end,
    case when r.response_kind='offer' then coalesce(rev.lead_time_days,r.lead_time_days) else r.lead_time_days end,
    case when r.response_kind='offer' then coalesce(rev.note,r.note) else r.note end,
    auth.uid(),clock_timestamp()
  )
  on conflict(post_id) do nothing;

  if not found then raise exception 'accepted terms already locked'; end if;

  update public.market_responses
  set status=case when id=r.id then 'accepted' else 'rejected' end,
      updated_at=clock_timestamp()
  where post_id=p.id and status='submitted';

  update public.market_bafo_requests
  set status='cancelled',updated_at=clock_timestamp()
  where post_id=p.id and status='requested' and response_id<>r.id;

  update public.market_posts set status='matched' where id=p.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_match','Teklifiniz kabul edildi',
    'WEONDU fırsatındaki yanıtınız kabul edildi. İşlem Odası Lite açıldı.',
    'market_post',p.id
  from public.company_members cm
  where cm.company_id=r.company_id and cm.user_id<>auth.uid();

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_response_closed','Fırsat sonuçlandı',
    'Yanıt verdiğiniz WEONDU fırsatı başka bir eşleşmeyle sonuçlandı.',
    'market_post',p.id
  from public.market_responses other
  join public.company_members cm on cm.company_id=other.company_id
  where other.post_id=p.id and other.id<>r.id and other.status='rejected' and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'market_response_accepted','market_post',p.id,
    jsonb_build_object(
      'response_id',r.id,
      'counterparty_company_id',r.company_id,
      'source_phase',phase,
      'amount',case when r.response_kind='offer' then coalesce(rev.amount,r.amount) else null end,
      'currency',case when r.response_kind='offer' then coalesce(rev.currency,r.currency) else null end
    )
  );
end $$;

create or replace function public.market_offer_comparison(p_post uuid)
returns table(
  response_id uuid,
  company_id uuid,
  company_name text,
  company_city text,
  response_kind text,
  response_status text,
  initial_amount numeric,
  initial_currency text,
  initial_lead_time_days integer,
  initial_note text,
  bafo_amount numeric,
  bafo_currency text,
  bafo_lead_time_days integer,
  bafo_note text,
  bafo_status text,
  bafo_deadline date,
  latest_amount numeric,
  latest_currency text,
  latest_lead_time_days integer,
  amount_change numeric,
  amount_change_pct numeric,
  comparable_change boolean,
  submitted_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.owns_market_post(p_post) and not public.is_admin()
  then raise exception 'not authorized'; end if;

  return query
  select
    r.id,
    r.company_id,
    c.name,
    c.city,
    r.response_kind,
    r.status,
    i.amount,
    i.currency,
    i.lead_time_days,
    i.note,
    b.amount,
    b.currency,
    b.lead_time_days,
    b.note,
    br.status,
    br.deadline,
    case when b.id is not null then b.amount else i.amount end,
    case when b.id is not null then b.currency else i.currency end,
    case when b.id is not null then b.lead_time_days else i.lead_time_days end,
    case when i.id is not null and b.id is not null and i.currency=b.currency then b.amount-i.amount else null end,
    case when i.id is not null and b.id is not null and i.currency=b.currency and i.amount<>0
      then round(((b.amount-i.amount)/i.amount)*100,2) else null end,
    (i.id is not null and b.id is not null and i.currency=b.currency),
    r.created_at
  from public.market_responses r
  join public.companies c on c.id=r.company_id
  left join public.market_offer_revisions i on i.response_id=r.id and i.round_no=1
  left join public.market_offer_revisions b on b.response_id=r.id and b.round_no=2
  left join public.market_bafo_requests br on br.response_id=r.id
  where r.post_id=p_post
  order by
    case r.status when 'accepted' then 0 when 'submitted' then 1 else 2 end,
    r.created_at asc;
end $$;

revoke execute on function public.market_offer_comparison(uuid) from public,anon;
grant execute on function public.market_offer_comparison(uuid) to authenticated;

create or replace function public.complete_market_post(p_post uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  p public.market_posts;
  r public.transaction_rooms;
  incomplete_count integer;
begin
  select * into p from public.market_posts where id=p_post for update;
  if p.id is null or p.status<>'matched'
     or not (public.is_admin() or public.is_company_member(p.company_id))
  then raise exception 'post cannot be completed'; end if;

  select * into r from public.transaction_rooms where operation_id=p_post for update;
  if r.operation_id is null or r.status<>'open'
  then raise exception 'open transaction room required'; end if;

  select count(*)::integer into incomplete_count
  from public.transaction_room_steps s
  where s.operation_id=p_post
    and s.step_code in ('documents_ready','delivery_or_work','completion_ready')
    and (s.owner_confirmed_at is null or s.counterparty_confirmed_at is null);

  if incomplete_count<>0
  then raise exception 'transaction room checklist is not complete'; end if;

  update public.market_posts set status='completed' where id=p_post;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_completed','İşlem tamamlandı',
    'WEONDU İşlem Odası kontrol listesi karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_post
  from public.company_members cm
  where cm.company_id in (r.owner_company_id,r.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_transaction_completed','transaction_room',p_post,
    jsonb_build_object('owner_company_id',r.owner_company_id,'counterparty_company_id',r.counterparty_company_id));
end $$;

revoke execute on function public.accept_market_response(uuid),
  public.complete_market_post(uuid)
from public,anon;
grant execute on function public.accept_market_response(uuid),
  public.complete_market_post(uuid)
to authenticated;

create or replace function public.transaction_room_summary(p_operation uuid)
returns table(
  operation_id uuid,module_code text,operation_status text,room_status text,
  owner_company_id uuid,owner_company_name text,counterparty_company_id uuid,counterparty_company_name text,
  subject text,amount_min numeric,amount_max numeric,currency text,lead_time_days integer
)
language plpgsql stable security definer
set search_path=public
as $$
declare r public.transaction_rooms;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or not public.can_access_transaction_room(p_operation) then raise exception 'not authorized'; end if;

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
      tl.title,coalesce(x.amount,tl.asking_price),coalesce(x.amount,tl.asking_price),coalesce(x.currency,tl.currency),null::integer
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
