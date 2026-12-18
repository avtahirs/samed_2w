-- WEONDU Faz 1 — Haricî Ödeme Durumu
-- WEONDU parayı tahsil etmez, tutmaz veya escrow hizmeti vermez; yalnız taraf beyanı, teyit ve kanıt durumunu kaydeder.
begin;

create table if not exists public.transaction_external_payments(
  operation_id uuid primary key references public.transaction_rooms(operation_id) on delete cascade,
  payer_company_id uuid not null references public.companies(id),
  payee_company_id uuid not null references public.companies(id),
  expected_amount numeric(16,2),
  currency text check(currency is null or currency in ('TRY','USD','EUR')),
  status text not null default 'pending' check(status in ('pending','declared_paid','confirmed','disputed')),
  paid_on date,
  payment_reference text,
  declaration_note text,
  declared_by uuid references public.profiles(id),
  declared_at timestamptz,
  confirmation_note text,
  confirmed_by uuid references public.profiles(id),
  confirmed_at timestamptz,
  dispute_note text,
  disputed_by uuid references public.profiles(id),
  disputed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint external_payment_distinct_parties check(payer_company_id<>payee_company_id),
  constraint external_payment_amount check(expected_amount is null or expected_amount>0),
  constraint external_payment_reference_len check(payment_reference is null or char_length(payment_reference)<=180),
  constraint external_payment_declaration_note_len check(declaration_note is null or char_length(declaration_note)<=2000),
  constraint external_payment_confirmation_note_len check(confirmation_note is null or char_length(confirmation_note)<=2000),
  constraint external_payment_dispute_note_len check(dispute_note is null or char_length(dispute_note)<=2000)
);

create index if not exists transaction_external_payments_status_idx
  on public.transaction_external_payments(status,updated_at desc);
create index if not exists transaction_external_payments_payer_idx
  on public.transaction_external_payments(payer_company_id,status);
create index if not exists transaction_external_payments_payee_idx
  on public.transaction_external_payments(payee_company_id,status);

create table if not exists public.transaction_external_payment_evidence(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_external_payments(operation_id) on delete cascade,
  document_id uuid not null unique references public.transaction_room_documents(id) on delete cascade,
  company_id uuid not null references public.companies(id),
  uploaded_by uuid not null references public.profiles(id),
  evidence_type text not null check(evidence_type in ('payment_receipt','bank_confirmation','invoice','other')),
  created_at timestamptz not null default now()
);

create index if not exists transaction_external_payment_evidence_operation_idx
  on public.transaction_external_payment_evidence(operation_id,created_at desc);

alter table public.transaction_external_payments enable row level security;
alter table public.transaction_external_payment_evidence enable row level security;

revoke all on public.transaction_external_payments,public.transaction_external_payment_evidence from anon,authenticated;
grant select on public.transaction_external_payments,public.transaction_external_payment_evidence to authenticated;

create or replace function public.transaction_external_payment_terms(p_operation uuid)
returns table(
  payer_company_id uuid,
  payee_company_id uuid,
  expected_amount numeric,
  currency text
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  market_kind text;
  market_amount numeric;
  market_currency text;
  transfer_amount numeric;
  transfer_currency text;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null then return; end if;

  if r.module_code='market' then
    select mp.kind,mt.amount,mt.currency
      into market_kind,market_amount,market_currency
    from public.market_posts mp
    left join public.market_accepted_terms mt on mt.post_id=mp.id
    where mp.id=p_operation;

    if market_kind in ('goods_demand','service_demand') then
      return query select r.owner_company_id,r.counterparty_company_id,market_amount,market_currency;
    elsif market_kind in ('goods_supply','service_supply') then
      return query select r.counterparty_company_id,r.owner_company_id,market_amount,market_currency;
    end if;
    return;
  elsif r.module_code='transfer' then
    select coalesce(x.amount,tl.asking_price),coalesce(x.currency,tl.currency)
      into transfer_amount,transfer_currency
    from public.transfer_listings tl
    left join public.transfer_offers x on x.listing_id=tl.id and x.status='accepted'
    where tl.id=p_operation
    order by x.updated_at desc nulls last
    limit 1;

    return query select r.counterparty_company_id,r.owner_company_id,transfer_amount,transfer_currency;
  elsif r.module_code='rental' then
    return query select r.owner_company_id,r.counterparty_company_id,null::numeric,'TRY'::text;
  elsif r.module_code='service' then
    return query select r.owner_company_id,r.counterparty_company_id,null::numeric,'TRY'::text;
  end if;
end $$;

create or replace function public.sync_transaction_external_payment()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare
  t record;
begin
  select * into t from public.transaction_external_payment_terms(new.operation_id);
  if t.payer_company_id is null or t.payee_company_id is null then return new; end if;

  insert into public.transaction_external_payments(
    operation_id,payer_company_id,payee_company_id,expected_amount,currency
  ) values(
    new.operation_id,t.payer_company_id,t.payee_company_id,t.expected_amount,t.currency
  )
  on conflict(operation_id) do update set
    payer_company_id=case when public.transaction_external_payments.status='pending'
      and public.transaction_external_payments.declared_at is null
      then excluded.payer_company_id else public.transaction_external_payments.payer_company_id end,
    payee_company_id=case when public.transaction_external_payments.status='pending'
      and public.transaction_external_payments.declared_at is null
      then excluded.payee_company_id else public.transaction_external_payments.payee_company_id end,
    expected_amount=case when public.transaction_external_payments.status='pending'
      and public.transaction_external_payments.declared_at is null
      then excluded.expected_amount else public.transaction_external_payments.expected_amount end,
    currency=case when public.transaction_external_payments.status='pending'
      and public.transaction_external_payments.declared_at is null
      then excluded.currency else public.transaction_external_payments.currency end,
    updated_at=clock_timestamp();

  return new;
end $$;

drop trigger if exists trg_transaction_external_payment_sync on public.transaction_rooms;
create trigger trg_transaction_external_payment_sync
after insert or update of module_code,owner_company_id,counterparty_company_id
on public.transaction_rooms
for each row execute function public.sync_transaction_external_payment();



-- Portable backfill without relying on trigger-record invocation.
insert into public.transaction_external_payments(
  operation_id,payer_company_id,payee_company_id,expected_amount,currency
)
select r.operation_id,t.payer_company_id,t.payee_company_id,t.expected_amount,t.currency
from public.transaction_rooms r
cross join lateral public.transaction_external_payment_terms(r.operation_id) t
where t.payer_company_id is not null and t.payee_company_id is not null
on conflict(operation_id) do nothing;

drop policy if exists transaction_external_payments_read on public.transaction_external_payments;
create policy transaction_external_payments_read on public.transaction_external_payments
for select to authenticated using(public.can_access_transaction_room(operation_id));

drop policy if exists transaction_external_payment_evidence_read on public.transaction_external_payment_evidence;
create policy transaction_external_payment_evidence_read on public.transaction_external_payment_evidence
for select to authenticated using(public.can_access_transaction_room(operation_id));

create or replace function public.external_payment_snapshot(p_operation uuid)
returns table(
  operation_id uuid,
  payer_company_id uuid,
  payer_company_name text,
  payee_company_id uuid,
  payee_company_name text,
  expected_amount numeric,
  currency text,
  status text,
  paid_on date,
  payment_reference text,
  declaration_note text,
  declared_at timestamptz,
  confirmation_note text,
  confirmed_at timestamptz,
  dispute_note text,
  disputed_at timestamptz,
  evidence_count integer,
  my_side text,
  can_declare_paid boolean,
  can_confirm_received boolean,
  can_dispute boolean,
  can_add_evidence boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  c uuid;
  p public.transaction_external_payments;
begin
  c:=public.current_company_id();
  select * into p from public.transaction_external_payments where operation_id=p_operation;
  if c is null or p.operation_id is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  return query
  select
    p.operation_id,
    p.payer_company_id,pc.name,
    p.payee_company_id,rc.name,
    p.expected_amount,p.currency,p.status,p.paid_on,p.payment_reference,p.declaration_note,p.declared_at,
    p.confirmation_note,p.confirmed_at,p.dispute_note,p.disputed_at,
    (select count(*)::integer from public.transaction_external_payment_evidence e where e.operation_id=p.operation_id),
    case when c=p.payer_company_id then 'payer' else 'payee' end,
    c=p.payer_company_id
      and p.status in ('pending','disputed')
      and public.current_company_has_permission('transaction.operate'),
    c=p.payee_company_id
      and p.status='declared_paid'
      and public.current_company_has_permission('transaction.confirm'),
    p.status in ('pending','declared_paid')
      and public.current_company_has_permission('transaction.dispute'),
    public.current_company_has_permission('transaction.operate')
      or public.current_company_has_permission('transaction.confirm')
  from public.companies pc
  cross join public.companies rc
  where pc.id=p.payer_company_id and rc.id=p.payee_company_id;
end $$;

create or replace function public.declare_external_payment_paid(
  p_operation uuid,p_paid_on date,p_reference text,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare p public.transaction_external_payments; r public.transaction_rooms; c uuid;
begin
  c:=public.current_company_id();
  select * into p from public.transaction_external_payments where operation_id=p_operation for update;
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if p.operation_id is null or r.status<>'open'
     or c<>p.payer_company_id
     or not public.current_company_has_permission('transaction.operate')
     or p.status not in ('pending','disputed')
  then raise exception 'payment declaration not permitted'; end if;

  if p_paid_on is null or p_paid_on>current_date+1 or p_paid_on<current_date-interval '2 years'
     or char_length(coalesce(p_reference,''))>180
     or char_length(coalesce(p_note,''))>2000
  then raise exception 'invalid payment declaration'; end if;

  update public.transaction_external_payments set
    status='declared_paid',paid_on=p_paid_on,
    payment_reference=nullif(trim(coalesce(p_reference,'')),''),
    declaration_note=nullif(trim(coalesce(p_note,'')),''),
    declared_by=auth.uid(),declared_at=clock_timestamp(),
    confirmation_note=null,confirmed_by=null,confirmed_at=null,
    dispute_note=null,disputed_by=null,disputed_at=null,
    updated_at=clock_timestamp()
  where operation_id=p_operation;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'external_payment_declared','Haricî ödeme beyan edildi',
    'Karşı taraf haricî ödemenin yapıldığını beyan etti. WEONDU ödeme işlemini gerçekleştirmez; kaydı inceleyip alındı teyidi verebilirsiniz.',
    'transaction_room',p_operation
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id=p.payee_company_id and cm.user_id<>auth.uid()
    and public.company_user_has_permission(p.payee_company_id,cm.user_id,'transaction.confirm');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'external_payment_declared','transaction_room',p_operation,
    jsonb_build_object('paid_on',p_paid_on,'reference_set',nullif(trim(coalesce(p_reference,'')),'') is not null));
end $$;

create or replace function public.confirm_external_payment_received(
  p_operation uuid,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare p public.transaction_external_payments; r public.transaction_rooms; c uuid;
begin
  c:=public.current_company_id();
  select * into p from public.transaction_external_payments where operation_id=p_operation for update;
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if p.operation_id is null or r.status<>'open'
     or c<>p.payee_company_id
     or p.status<>'declared_paid'
     or not public.current_company_has_permission('transaction.confirm')
  then raise exception 'payment confirmation not permitted'; end if;
  if char_length(coalesce(p_note,''))>2000 then raise exception 'confirmation note too long'; end if;

  update public.transaction_external_payments set
    status='confirmed',
    confirmation_note=nullif(trim(coalesce(p_note,'')),''),
    confirmed_by=auth.uid(),confirmed_at=clock_timestamp(),
    updated_at=clock_timestamp()
  where operation_id=p_operation;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'external_payment_confirmed','Haricî ödeme alındı teyidi',
    'Karşı taraf, haricî ödeme beyanını alındı olarak teyit etti.',
    'transaction_room',p_operation
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id=p.payer_company_id and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'external_payment_confirmed','transaction_room',p_operation,'{}'::jsonb);
end $$;

create or replace function public.dispute_external_payment(
  p_operation uuid,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare p public.transaction_external_payments; r public.transaction_rooms; c uuid; other_company uuid;
begin
  c:=public.current_company_id();
  select * into p from public.transaction_external_payments where operation_id=p_operation for update;
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if p.operation_id is null or r.status<>'open'
     or c not in (p.payer_company_id,p.payee_company_id)
     or p.status not in ('pending','declared_paid')
     or not public.current_company_has_permission('transaction.dispute')
  then raise exception 'payment dispute not permitted'; end if;
  if char_length(trim(coalesce(p_note,''))) not between 10 and 2000
  then raise exception 'payment dispute note must be 10–2000 characters'; end if;

  other_company:=case when c=p.payer_company_id then p.payee_company_id else p.payer_company_id end;

  update public.transaction_external_payments set
    status='disputed',dispute_note=trim(p_note),
    disputed_by=auth.uid(),disputed_at=clock_timestamp(),
    updated_at=clock_timestamp()
  where operation_id=p_operation;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'external_payment_disputed','Haricî ödeme durumunda uyuşmazlık',
    'İşlemdeki haricî ödeme durumu taraflardan biri tarafından uyuşmazlık olarak işaretlendi.',
    'transaction_room',p_operation
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id=other_company and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'external_payment_disputed','transaction_room',p_operation,
    jsonb_build_object('note',trim(p_note)));
end $$;

create or replace function public.register_external_payment_evidence_file(
  p_operation uuid,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint,p_evidence_type text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  p public.transaction_external_payments;
  c uuid;
  expected_prefix text;
  doc_id uuid;
  evidence_id uuid;
begin
  c:=public.current_company_id();
  select * into p from public.transaction_external_payments where operation_id=p_operation;
  if p.operation_id is null
     or c not in (p.payer_company_id,p.payee_company_id)
     or not public.can_access_transaction_room(p_operation)
     or not (
       public.current_company_has_permission('transaction.operate')
       or public.current_company_has_permission('transaction.confirm')
     )
  then raise exception 'payment evidence permission required'; end if;

  if p_evidence_type not in ('payment_receipt','bank_confirmation','invoice','other')
     or p_title is null or char_length(trim(p_title)) not between 1 and 180
     or p_file_size not between 1 and 10485760
     or p_mime_type not in ('application/pdf','image/jpeg','image/png','image/webp')
  then raise exception 'invalid payment evidence'; end if;

  expected_prefix:=p_operation::text||'/shared/'||c::text||'/';
  if p_storage_path is null or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
     or p_storage_path like '%..%' or p_storage_path like '%\%'
  then raise exception 'invalid payment evidence storage path'; end if;

  insert into public.transaction_room_documents(
    operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size
  ) values(
    p_operation,c,auth.uid(),'shared',trim(p_title),p_storage_path,p_mime_type,p_file_size
  ) returning id into doc_id;

  insert into public.transaction_external_payment_evidence(
    operation_id,document_id,company_id,uploaded_by,evidence_type
  ) values(
    p_operation,doc_id,c,auth.uid(),p_evidence_type
  ) returning id into evidence_id;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'external_payment_evidence_added','transaction_room',p_operation,
    jsonb_build_object('evidence_id',evidence_id,'document_id',doc_id,'evidence_type',p_evidence_type));

  return evidence_id;
end $$;

revoke execute on function
  public.transaction_external_payment_terms(uuid),
  public.sync_transaction_external_payment()
from public,anon,authenticated;

revoke execute on function
  public.external_payment_snapshot(uuid),
  public.declare_external_payment_paid(uuid,date,text,text),
  public.confirm_external_payment_received(uuid,text),
  public.dispute_external_payment(uuid,text),
  public.register_external_payment_evidence_file(uuid,text,text,text,bigint,text)
from public,anon;

grant execute on function
  public.external_payment_snapshot(uuid),
  public.declare_external_payment_paid(uuid,date,text,text),
  public.confirm_external_payment_received(uuid,text),
  public.dispute_external_payment(uuid,text),
  public.register_external_payment_evidence_file(uuid,text,text,text,bigint,text)
to authenticated;

commit;
