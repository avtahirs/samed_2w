-- WEONDU Faz 1 — Kanıt düzeyli işlem sonucu
-- Sonuç güven seviyesi: beyan -> karşılıklı teyit -> belge destekli sonuç.
begin;

create table if not exists public.transaction_result_declarations(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  result_code text not null check(result_code in ('completed','partial','not_completed','cancelled_by_agreement')),
  result_date date not null,
  summary text,
  declared_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(operation_id,company_id),
  foreign key(company_id,declared_by) references public.company_members(company_id,user_id) on delete restrict,
  constraint transaction_result_summary_len check(summary is null or char_length(summary)<=3000)
);

create index if not exists transaction_result_declarations_operation_idx
  on public.transaction_result_declarations(operation_id,updated_at desc);

create table if not exists public.transaction_result_evidence(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  document_id uuid not null unique references public.transaction_room_documents(id) on delete restrict,
  company_id uuid not null references public.companies(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  evidence_type text not null check(evidence_type in (
    'delivery_receipt','acceptance_certificate','inspection_report',
    'completion_document','photo_video','other'
  )),
  created_at timestamptz not null default now(),
  foreign key(company_id,uploaded_by) references public.company_members(company_id,user_id) on delete restrict
);

create index if not exists transaction_result_evidence_operation_idx
  on public.transaction_result_evidence(operation_id,created_at desc);

alter table public.transaction_result_declarations enable row level security;
alter table public.transaction_result_evidence enable row level security;

revoke all on public.transaction_result_declarations,public.transaction_result_evidence from anon,authenticated;
grant select on public.transaction_result_declarations,public.transaction_result_evidence to authenticated;

drop policy if exists transaction_result_declarations_read on public.transaction_result_declarations;
create policy transaction_result_declarations_read on public.transaction_result_declarations
for select to authenticated using(public.can_access_transaction_room(operation_id));

drop policy if exists transaction_result_evidence_read on public.transaction_result_evidence;
create policy transaction_result_evidence_read on public.transaction_result_evidence
for select to authenticated using(public.can_access_transaction_room(operation_id));

create or replace function public.transaction_result_window_open(p_operation uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.transaction_rooms r
    where r.operation_id=p_operation
      and (
        r.status='completed'
        or exists(
          select 1 from public.transaction_milestones m
          where m.operation_id=r.operation_id
            and m.milestone_code='completion_ready'
            and m.completed_at is not null
        )
      )
  )
$$;

create or replace function public.declare_transaction_result(
  p_operation uuid,p_result_code text,p_result_date date,p_summary text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  c uuid;
  v uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation;

  if c is null or r.operation_id is null
     or c not in (r.owner_company_id,r.counterparty_company_id)
     or not public.can_access_transaction_room(p_operation)
     or not public.current_company_has_permission('transaction.confirm')
     or not public.transaction_result_window_open(p_operation)
  then raise exception 'transaction result declaration not permitted'; end if;

  if p_result_code not in ('completed','partial','not_completed','cancelled_by_agreement')
     or p_result_date is null
     or p_result_date>current_date+1
     or p_result_date<current_date-interval '2 years'
     or char_length(coalesce(p_summary,''))>3000
  then raise exception 'invalid transaction result declaration'; end if;

  insert into public.transaction_result_declarations(
    operation_id,company_id,result_code,result_date,summary,declared_by
  ) values(
    p_operation,c,p_result_code,p_result_date,nullif(trim(coalesce(p_summary,'')),''),auth.uid()
  )
  on conflict(operation_id,company_id) do update set
    result_code=excluded.result_code,
    result_date=excluded.result_date,
    summary=excluded.summary,
    declared_by=auth.uid(),
    updated_at=clock_timestamp()
  returning id into v;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'transaction_result_declared','İşlem sonucu beyan edildi',
    'Karşı taraf işlem sonucunu beyan etti. Sonuç kaydını inceleyip kendi beyanınızı girerek teyit düzeyini yükseltebilirsiniz.',
    'transaction_room',p_operation
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id and p.is_active
  where cm.company_id=case when c=r.owner_company_id then r.counterparty_company_id else r.owner_company_id end
    and cm.user_id<>auth.uid()
    and public.company_user_has_permission(cm.company_id,cm.user_id,'transaction.confirm');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_result_declared','transaction_room',p_operation,
    jsonb_build_object('result_code',p_result_code,'result_date',p_result_date));

  return v;
end $$;

create or replace function public.register_transaction_result_evidence_file(
  p_operation uuid,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint,p_evidence_type text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  c uuid;
  expected_prefix text;
  doc_id uuid;
  evidence_id uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation;

  if c is null or r.operation_id is null
     or c not in (r.owner_company_id,r.counterparty_company_id)
     or not public.can_access_transaction_room(p_operation)
     or not public.transaction_result_window_open(p_operation)
     or not (
       public.current_company_has_permission('transaction.operate')
       or public.current_company_has_permission('transaction.confirm')
     )
  then raise exception 'transaction result evidence permission required'; end if;

  if p_evidence_type not in (
       'delivery_receipt','acceptance_certificate','inspection_report',
       'completion_document','photo_video','other'
     )
     or p_title is null or char_length(trim(p_title)) not between 1 and 180
     or p_file_size not between 1 and 20971520
     or p_mime_type not in ('application/pdf','image/jpeg','image/png','image/webp','video/mp4')
  then raise exception 'invalid transaction result evidence'; end if;

  expected_prefix:=p_operation::text||'/shared/'||c::text||'/';
  if p_storage_path is null
     or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
     or p_storage_path like '%..%' or p_storage_path like '%\%'
  then raise exception 'invalid transaction result evidence storage path'; end if;

  insert into public.transaction_room_documents(
    operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size
  ) values(
    p_operation,c,auth.uid(),'shared',trim(p_title),p_storage_path,p_mime_type,p_file_size
  ) returning id into doc_id;

  insert into public.transaction_result_evidence(
    operation_id,document_id,company_id,uploaded_by,evidence_type
  ) values(
    p_operation,doc_id,c,auth.uid(),p_evidence_type
  ) returning id into evidence_id;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_result_evidence_added','transaction_room',p_operation,
    jsonb_build_object('evidence_id',evidence_id,'document_id',doc_id,'evidence_type',p_evidence_type));

  return evidence_id;
end $$;

create or replace function public.transaction_result_snapshot(p_operation uuid)
returns table(
  operation_id uuid,
  my_company_id uuid,
  counterparty_company_id uuid,
  my_result_code text,
  my_result_date date,
  my_summary text,
  my_declared_at timestamptz,
  counterparty_result_code text,
  counterparty_result_date date,
  counterparty_summary text,
  counterparty_declared_at timestamptz,
  declaration_count integer,
  evidence_count integer,
  evidence_company_count integer,
  result_agreement boolean,
  evidence_level text,
  evidence_level_label text,
  can_declare boolean,
  can_add_evidence boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  c uuid;
  other_company uuid;
  mine public.transaction_result_declarations;
  theirs public.transaction_result_declarations;
  ev_count integer;
  ev_company_count integer;
  decl_count integer;
  agree boolean;
  level_code text;
  level_label text;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if c is null or r.operation_id is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then other_company:=r.counterparty_company_id;
  elsif c=r.counterparty_company_id then other_company:=r.owner_company_id;
  else raise exception 'not authorized'; end if;

  select * into mine
  from public.transaction_result_declarations
  where operation_id=p_operation and company_id=c;

  select * into theirs
  from public.transaction_result_declarations
  where operation_id=p_operation and company_id=other_company;

  select count(*)::integer into decl_count
  from public.transaction_result_declarations
  where operation_id=p_operation;

  select count(*)::integer,count(distinct company_id)::integer
    into ev_count,ev_company_count
  from public.transaction_result_evidence
  where operation_id=p_operation;

  agree:=mine.id is not null and theirs.id is not null and mine.result_code=theirs.result_code;

  if mine.id is not null and theirs.id is not null and not agree then
    level_code:='disputed';
    level_label:='Beyanlar uyuşmuyor';
  elsif agree and ev_count>0 then
    level_code:='documented';
    level_label:='Belge destekli karşılıklı teyit';
  elsif agree then
    level_code:='mutual';
    level_label:='Karşılıklı teyit';
  elsif decl_count>0 then
    level_code:='declared';
    level_label:='Tek taraflı beyan';
  else
    level_code:='none';
    level_label:='Sonuç beyanı yok';
  end if;

  return query select
    p_operation,c,other_company,
    mine.result_code,mine.result_date,mine.summary,mine.updated_at,
    theirs.result_code,theirs.result_date,theirs.summary,theirs.updated_at,
    decl_count,ev_count,ev_company_count,agree,level_code,level_label,
    public.transaction_result_window_open(p_operation)
      and public.current_company_has_permission('transaction.confirm'),
    public.transaction_result_window_open(p_operation)
      and (
        public.current_company_has_permission('transaction.operate')
        or public.current_company_has_permission('transaction.confirm')
      );
end $$;

create or replace function public.guard_transaction_evidence_document_delete()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if exists(select 1 from public.transaction_external_payment_evidence e where e.document_id=old.id)
     or exists(select 1 from public.transaction_result_evidence e where e.document_id=old.id)
  then raise exception 'evidence-linked transaction document cannot be deleted'; end if;
  return old;
end $$;

drop trigger if exists trg_guard_transaction_evidence_document_delete on public.transaction_room_documents;
create trigger trg_guard_transaction_evidence_document_delete
before delete on public.transaction_room_documents
for each row execute function public.guard_transaction_evidence_document_delete();

revoke execute on function
  public.transaction_result_window_open(uuid),
  public.guard_transaction_evidence_document_delete()
from public,anon,authenticated;

revoke execute on function
  public.declare_transaction_result(uuid,text,date,text),
  public.register_transaction_result_evidence_file(uuid,text,text,text,bigint,text),
  public.transaction_result_snapshot(uuid)
from public,anon;

grant execute on function
  public.declare_transaction_result(uuid,text,date,text),
  public.register_transaction_result_evidence_file(uuid,text,text,text,bigint,text),
  public.transaction_result_snapshot(uuid)
to authenticated;

commit;
