begin;

-- WEONDU Transaction Milestone Engine
-- Keeps legacy transaction_room_steps for compatibility, but moves live workflow to structured milestones.

create table if not exists public.transaction_milestones(
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  milestone_code text not null,
  title text not null,
  sort_order integer not null,
  responsible_company_id uuid references public.companies(id),
  is_required boolean not null default true,
  optional_allowed boolean not null default false,
  document_required boolean not null default false,
  acceptance_criteria text,
  due_at timestamptz,
  owner_confirmed_at timestamptz,
  owner_confirmed_by uuid references public.profiles(id),
  counterparty_confirmed_at timestamptz,
  counterparty_confirmed_by uuid references public.profiles(id),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key(operation_id,milestone_code),
  constraint transaction_milestone_code check(milestone_code ~ '^[a-z0-9_]{2,60}$'),
  constraint transaction_milestone_title check(char_length(title) between 2 and 180),
  constraint transaction_milestone_order check(sort_order between 1 and 10000),
  constraint transaction_milestone_criteria check(acceptance_criteria is null or char_length(acceptance_criteria)<=3000)
);

create index if not exists transaction_milestones_operation_order_idx
  on public.transaction_milestones(operation_id,sort_order);
create index if not exists transaction_milestones_due_idx
  on public.transaction_milestones(due_at)
  where completed_at is null and due_at is not null;

create table if not exists public.transaction_milestone_events(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null,
  milestone_code text not null,
  event_type text not null,
  actor_id uuid references public.profiles(id),
  company_id uuid references public.companies(id),
  body text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  foreign key(operation_id,milestone_code)
    references public.transaction_milestones(operation_id,milestone_code) on delete cascade,
  constraint transaction_milestone_event_type check(event_type in (
    'created','configured','owner_confirmed','counterparty_confirmed',
    'completed','revoked','downstream_reset','document_linked'
  )),
  constraint transaction_milestone_event_body check(body is null or char_length(body)<=3000)
);

create index if not exists transaction_milestone_events_operation_idx
  on public.transaction_milestone_events(operation_id,created_at desc);

alter table public.transaction_room_documents
  add column if not exists milestone_code text;

alter table public.transaction_room_documents
  drop constraint if exists transaction_room_documents_milestone_fk;
alter table public.transaction_room_documents
  add constraint transaction_room_documents_milestone_fk
  foreign key(operation_id,milestone_code)
  references public.transaction_milestones(operation_id,milestone_code)
  on delete set null;

create index if not exists transaction_room_documents_milestone_idx
  on public.transaction_room_documents(operation_id,milestone_code)
  where milestone_code is not null;

alter table public.transaction_milestones enable row level security;
alter table public.transaction_milestone_events enable row level security;

drop policy if exists transaction_milestones_read on public.transaction_milestones;
create policy transaction_milestones_read on public.transaction_milestones
for select to authenticated using(public.can_access_transaction_room(operation_id));

drop policy if exists transaction_milestone_events_read on public.transaction_milestone_events;
create policy transaction_milestone_events_read on public.transaction_milestone_events
for select to authenticated using(public.can_access_transaction_room(operation_id));

revoke all on public.transaction_milestones,public.transaction_milestone_events from anon,authenticated;
grant select on public.transaction_milestones,public.transaction_milestone_events to authenticated;

create or replace function public.ensure_transaction_milestones(p_operation uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  market_kind text;
  supplier uuid;
  buyer uuid;
  done_at timestamptz;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null then return; end if;

  done_at:=case when r.status='completed' then coalesce(r.closed_at,r.updated_at,r.opened_at,clock_timestamp()) else null end;

  if r.module_code='market' then
    select kind into market_kind from public.market_posts where id=p_operation;
    if market_kind in ('goods_demand','service_demand') then
      buyer:=r.owner_company_id; supplier:=r.counterparty_company_id;
    else
      supplier:=r.owner_company_id; buyer:=r.counterparty_company_id;
    end if;

    if market_kind in ('goods_demand','goods_supply') then
      insert into public.transaction_milestones(
        operation_id,milestone_code,title,sort_order,responsible_company_id,
        is_required,optional_allowed,document_required,acceptance_criteria,
        owner_confirmed_at,counterparty_confirmed_at,completed_at
      ) values
        (p_operation,'offer_accepted','Teklif ve ticari koşullar kabul edildi',10,null,true,false,false,
          'Kabul edilen teklif / BAFO koşulları işlem kaydına kilitlenmiştir.',
          coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp())),
        (p_operation,'technical_scope_locked','Teknik kapsam ve şartname kilitlendi',20,null,true,false,true,
          'Teknik şartname, ölçü, kalite kriteri ve teslim kapsamı iki tarafça kabul edilir.',
          done_at,done_at,done_at),
        (p_operation,'sample_approval','Numune / prototip onayı',30,supplier,false,true,true,
          'Numune gereken işlemlerde numune veya prototip sonucu ortak belgeyle kayıt altına alınır.',
          done_at,done_at,done_at),
        (p_operation,'production_completed','Üretim / hazırlık tamamlandı',40,supplier,true,false,false,
          'Tedarikçi kabul edilen kapsamın üretim veya hazırlık aşamasını tamamladığını beyan eder.',
          done_at,done_at,done_at),
        (p_operation,'quality_control_passed','Kalite kontrol tamamlandı',50,supplier,true,false,true,
          'Kontrol sonucu veya uygunluk kaydı ortak veri odasında bulunur.',
          done_at,done_at,done_at),
        (p_operation,'shipment_dispatched','Sevkiyat gerçekleştirildi',60,supplier,true,false,true,
          'Sevkiyat belgesi, taşıma kaydı veya eşdeğer kanıt ortak veri odasına eklenir.',
          done_at,done_at,done_at),
        (p_operation,'delivery_accepted','Teslim kabul edildi',70,buyer,true,false,true,
          'Alıcı teslimi veya teslim tutanağını kontrol ederek kabul eder.',
          done_at,done_at,done_at),
        (p_operation,'completion_ready','İşlem kapanışa hazır',80,null,true,false,false,
          'Tüm zorunlu aşamalar tamamlanmış, taraflar kapanışa hazır olduğunu teyit etmiştir.',
          done_at,done_at,done_at)
      on conflict(operation_id,milestone_code) do nothing;
    else
      insert into public.transaction_milestones(
        operation_id,milestone_code,title,sort_order,responsible_company_id,
        is_required,optional_allowed,document_required,acceptance_criteria,
        owner_confirmed_at,counterparty_confirmed_at,completed_at
      ) values
        (p_operation,'offer_accepted','Teklif ve ticari koşullar kabul edildi',10,null,true,false,false,
          'Kabul edilen ticari koşullar işlem kaydına kilitlenmiştir.',
          coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp())),
        (p_operation,'scope_locked','Hizmet kapsamı kilitlendi',20,null,true,false,true,
          'Teslim edilecek hizmet, kabul kriteri ve termin iki tarafça netleştirilir.',
          done_at,done_at,done_at),
        (p_operation,'work_started','Hizmet / çalışma başladı',30,supplier,true,false,false,
          'Hizmeti sağlayan taraf çalışmanın başladığını teyit eder.',
          done_at,done_at,done_at),
        (p_operation,'work_completed','Hizmet / çalışma tamamlandı',40,supplier,true,false,true,
          'Çıktı veya teslim belgesi ortak alana eklenir.',
          done_at,done_at,done_at),
        (p_operation,'service_accepted','Hizmet sonucu kabul edildi',50,buyer,true,false,false,
          'Hizmet alan taraf kabul kriterlerine göre sonucu onaylar.',
          done_at,done_at,done_at),
        (p_operation,'completion_ready','İşlem kapanışa hazır',60,null,true,false,false,
          'Tüm zorunlu aşamalar tamamlanmış ve taraflar kapanışa hazırdır.',
          done_at,done_at,done_at)
      on conflict(operation_id,milestone_code) do nothing;
    end if;

  elsif r.module_code='service' then
    supplier:=r.counterparty_company_id; buyer:=r.owner_company_id;
    insert into public.transaction_milestones(
      operation_id,milestone_code,title,sort_order,responsible_company_id,
      is_required,optional_allowed,document_required,acceptance_criteria,
      owner_confirmed_at,counterparty_confirmed_at,completed_at
    ) values
      (p_operation,'offer_accepted','Servis teklifi kabul edildi',10,null,true,false,false,
        'Kabul edilen servis teklifi işlem kaydına alınmıştır.',
        coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp())),
      (p_operation,'intake_access','Cihaz / saha erişimi sağlandı',20,buyer,true,false,false,
        'Cihaz teslimi veya saha erişimi servis sağlayıcıya sağlanmıştır.',
        done_at,done_at,done_at),
      (p_operation,'diagnosis_approved','Teşhis ve işlem kapsamı onaylandı',30,supplier,true,false,true,
        'Teşhis, kapsam ve gerekli ise revize iş planı ortak belgeyle kayıt altına alınır.',
        done_at,done_at,done_at),
      (p_operation,'repair_work_completed','Servis / onarım tamamlandı',40,supplier,true,false,false,
        'Servis sağlayıcı teknik çalışmanın tamamlandığını beyan eder.',
        done_at,done_at,done_at),
      (p_operation,'testing_passed','Test / kalite kontrol geçti',50,supplier,true,false,true,
        'Test veya kontrol sonucu ortak veri odasına eklenir.',
        done_at,done_at,done_at),
      (p_operation,'return_delivery_accepted','İade / teslim kabul edildi',60,buyer,true,false,false,
        'Müşteri cihaz veya hizmet sonucunu teslim aldığını onaylar.',
        done_at,done_at,done_at),
      (p_operation,'completion_ready','İşlem kapanışa hazır',70,null,true,false,false,
        'Tüm servis aşamaları tamamlanmış ve taraflar kapanışa hazırdır.',
        done_at,done_at,done_at)
    on conflict(operation_id,milestone_code) do nothing;

  elsif r.module_code='rental' then
    supplier:=r.counterparty_company_id; buyer:=r.owner_company_id;
    insert into public.transaction_milestones(
      operation_id,milestone_code,title,sort_order,responsible_company_id,
      is_required,optional_allowed,document_required,acceptance_criteria,
      owner_confirmed_at,counterparty_confirmed_at,completed_at
    ) values
      (p_operation,'offer_accepted','Kiralama teklifi kabul edildi',10,null,true,false,false,
        'Kabul edilen kiralama koşulları işlem kaydına alınmıştır.',
        coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp())),
      (p_operation,'handover_ready','Ekipman teslimata hazır',20,supplier,true,false,false,
        'Kiralayan ekipmanın teslimata hazır olduğunu teyit eder.',
        done_at,done_at,done_at),
      (p_operation,'handover_accepted','İlk teslim kabul edildi',30,buyer,true,false,true,
        'Teslim tutanağı veya ekipman durum kaydı ortak alanda bulunur.',
        done_at,done_at,done_at),
      (p_operation,'rental_period_completed','Kullanım dönemi tamamlandı',40,null,true,false,false,
        'Kiralama dönemi ve kullanım yükümlülükleri tamamlanmıştır.',
        done_at,done_at,done_at),
      (p_operation,'return_completed','İade gerçekleştirildi',50,buyer,true,false,true,
        'İade veya taşıma belgesi ortak alana eklenir.',
        done_at,done_at,done_at),
      (p_operation,'return_inspection','İade kontrolü tamamlandı',60,supplier,true,false,true,
        'İade sonrası durum / hasar kontrolü kayıt altına alınır.',
        done_at,done_at,done_at),
      (p_operation,'completion_ready','İşlem kapanışa hazır',70,null,true,false,false,
        'Kiralama süreci karşılıklı olarak kapanışa hazırdır.',
        done_at,done_at,done_at)
    on conflict(operation_id,milestone_code) do nothing;

  elsif r.module_code='transfer' then
    supplier:=r.owner_company_id; buyer:=r.counterparty_company_id;
    insert into public.transaction_milestones(
      operation_id,milestone_code,title,sort_order,responsible_company_id,
      is_required,optional_allowed,document_required,acceptance_criteria,
      owner_confirmed_at,counterparty_confirmed_at,completed_at
    ) values
      (p_operation,'offer_accepted','Devir teklifi kabul edildi',10,null,true,false,false,
        'Kabul edilen teklif ve devir koşulları işlem kaydına alınmıştır.',
        coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp()),coalesce(done_at,clock_timestamp())),
      (p_operation,'inspection_completed','İnceleme / durum tespiti tamamlandı',20,buyer,true,false,true,
        'Makine, ekipman veya stok incelemesi ve durum kaydı ortak alanda bulunur.',
        done_at,done_at,done_at),
      (p_operation,'handover_documents_ready','Devir / teslim belgeleri hazır',30,supplier,true,false,true,
        'Devir, teslim veya taşıma için gerekli belgeler ortak alana eklenir.',
        done_at,done_at,done_at),
      (p_operation,'handover_completed','Fizikî / hukuki devir tamamlandı',40,supplier,true,false,true,
        'Teslim veya devir işlemini gösteren kanıt ortak veri odasında bulunur.',
        done_at,done_at,done_at),
      (p_operation,'transfer_accepted','Devir alıcı tarafından kabul edildi',50,buyer,true,false,false,
        'Alıcı teslim/devir sonucunu kabul eder.',
        done_at,done_at,done_at),
      (p_operation,'completion_ready','İşlem kapanışa hazır',60,null,true,false,false,
        'Devir işlemi iki taraf bakımından kapanışa hazırdır.',
        done_at,done_at,done_at)
    on conflict(operation_id,milestone_code) do nothing;
  end if;

  insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,body)
  select m.operation_id,m.milestone_code,'created','Milestone motoru tarafından oluşturuldu'
  from public.transaction_milestones m
  where m.operation_id=p_operation
    and not exists(
      select 1 from public.transaction_milestone_events e
      where e.operation_id=m.operation_id and e.milestone_code=m.milestone_code and e.event_type='created'
    );
end $$;

create or replace function public.transaction_milestones_ready(p_operation uuid)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare incomplete_count integer;
begin
  if not public.can_access_transaction_room(p_operation) and not public.is_admin()
  then raise exception 'not authorized'; end if;

  select count(*)::integer into incomplete_count
  from public.transaction_milestones m
  where m.operation_id=p_operation
    and m.is_required
    and m.completed_at is null;

  return incomplete_count=0
    and exists(
      select 1 from public.transaction_milestones
      where operation_id=p_operation and milestone_code='completion_ready' and completed_at is not null
    );
end $$;

create or replace function public.configure_transaction_milestone(
  p_operation uuid,p_code text,p_due_at timestamptz,p_acceptance_criteria text,
  p_document_required boolean,p_is_required boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  if m.completed_at is not null or m.owner_confirmed_at is not null or m.counterparty_confirmed_at is not null
    or exists(
      select 1 from public.transaction_milestones x
      where x.operation_id=p_operation and x.sort_order>m.sort_order
        and (x.owner_confirmed_at is not null or x.counterparty_confirmed_at is not null or x.completed_at is not null)
    )
  then raise exception 'milestone configuration is locked after confirmation activity'; end if;

  if char_length(coalesce(p_acceptance_criteria,''))>3000
    or (not m.optional_allowed and coalesce(p_is_required,true)<>m.is_required)
  then raise exception 'invalid milestone configuration'; end if;

  update public.transaction_milestones
  set due_at=p_due_at,
      acceptance_criteria=nullif(trim(coalesce(p_acceptance_criteria,'')),''),
      document_required=coalesce(p_document_required,false),
      is_required=case when optional_allowed then coalesce(p_is_required,false) else true end,
      updated_at=clock_timestamp()
  where operation_id=p_operation and milestone_code=p_code;

  insert into public.transaction_milestone_events(
    operation_id,milestone_code,event_type,actor_id,company_id,body,metadata
  ) values(
    p_operation,p_code,'configured',auth.uid(),c,'Aşama koşulları güncellendi',
    jsonb_build_object(
      'due_at',p_due_at,
      'document_required',coalesce(p_document_required,false),
      'is_required',case when m.optional_allowed then coalesce(p_is_required,false) else true end
    )
  );

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.confirm_transaction_milestone(p_operation uuid,p_code text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
  prior_incomplete integer;
  first_confirmation boolean;
  completed_now boolean:=false;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  select count(*)::integer into prior_incomplete
  from public.transaction_milestones x
  where x.operation_id=p_operation
    and x.sort_order<m.sort_order
    and x.is_required
    and x.completed_at is null;

  if prior_incomplete<>0 then
    raise exception 'previous required milestone must be completed first';
  end if;

  if m.document_required and not exists(
    select 1 from public.transaction_room_documents d
    where d.operation_id=p_operation and d.milestone_code=p_code and d.layer='shared'
  ) then
    raise exception 'shared milestone document required';
  end if;

  first_confirmation:=m.owner_confirmed_at is null and m.counterparty_confirmed_at is null;
  if first_confirmation and m.responsible_company_id is not null and c<>m.responsible_company_id
  then raise exception 'responsible party must confirm first'; end if;

  if c=r.owner_company_id then
    if m.owner_confirmed_at is not null then raise exception 'already confirmed'; end if;
    update public.transaction_milestones
    set owner_confirmed_at=clock_timestamp(),owner_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'owner_confirmed',auth.uid(),c,'İşlem sahibi aşamayı onayladı');
  elsif c=r.counterparty_company_id then
    if m.counterparty_confirmed_at is not null then raise exception 'already confirmed'; end if;
    update public.transaction_milestones
    set counterparty_confirmed_at=clock_timestamp(),counterparty_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'counterparty_confirmed',auth.uid(),c,'Karşı taraf aşamayı onayladı');
  else
    raise exception 'not authorized';
  end if;

  update public.transaction_milestones
  set completed_at=clock_timestamp(),updated_at=clock_timestamp()
  where operation_id=p_operation and milestone_code=p_code
    and owner_confirmed_at is not null and counterparty_confirmed_at is not null
    and completed_at is null;

  if found then
    completed_now:=true;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'completed',auth.uid(),c,'Aşama iki taraflı onayla tamamlandı');
  end if;

  if completed_now then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'milestone_completed','İşlem aşaması tamamlandı',
      m.title||' aşaması iki taraflı onayla tamamlandı.',
      'transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id)
      and cm.user_id<>auth.uid();
  else
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'milestone_confirmation_needed','Aşama onayınız bekleniyor',
      m.title||' aşamasında karşı tarafın onayı kaydedildi. İnceleyip onaylayabilirsiniz.',
      'transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id)
      and cm.company_id<>c;
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.revoke_transaction_milestone(p_operation uuid,p_code text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
  reset_count integer;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then
    if m.owner_confirmed_at is null then raise exception 'no confirmation to revoke'; end if;
    update public.transaction_milestones
    set owner_confirmed_at=null,owner_confirmed_by=null,completed_at=null,updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
  elsif c=r.counterparty_company_id then
    if m.counterparty_confirmed_at is null then raise exception 'no confirmation to revoke'; end if;
    update public.transaction_milestones
    set counterparty_confirmed_at=null,counterparty_confirmed_by=null,completed_at=null,updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
  else
    raise exception 'not authorized';
  end if;

  insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
  values(p_operation,p_code,'revoked',auth.uid(),c,'Aşama onayı geri alındı');

  update public.transaction_milestones
  set owner_confirmed_at=null,owner_confirmed_by=null,
      counterparty_confirmed_at=null,counterparty_confirmed_by=null,
      completed_at=null,updated_at=clock_timestamp()
  where operation_id=p_operation and sort_order>m.sort_order
    and (owner_confirmed_at is not null or counterparty_confirmed_at is not null or completed_at is not null);

  get diagnostics reset_count=row_count;

  if reset_count>0 then
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body,metadata)
    values(
      p_operation,p_code,'downstream_reset',auth.uid(),c,
      'Önceki aşama geri alındığı için sonraki onaylar sıfırlandı',
      jsonb_build_object('reset_milestones',reset_count)
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.register_transaction_room_document_v2(
  p_operation uuid,p_layer text,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint,p_milestone text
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

  if p_milestone is not null then
    if p_layer<>'shared' then raise exception 'milestone evidence must be shared'; end if;
    if not exists(
      select 1 from public.transaction_milestones
      where operation_id=p_operation and milestone_code=p_milestone
    ) then raise exception 'milestone not found'; end if;
  end if;

  expected_prefix:=p_operation::text||'/'||p_layer||'/'||c::text||'/';
  if p_storage_path is null or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
  then raise exception 'invalid storage path'; end if;

  if not exists(
    select 1 from storage.objects o
    where o.bucket_id='transaction-room-docs'
      and o.name=p_storage_path
      and o.owner_id=auth.uid()::text
  ) then raise exception 'uploaded storage object required'; end if;

  insert into public.transaction_room_documents(
    operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size,milestone_code
  ) values(
    p_operation,c,auth.uid(),p_layer,trim(p_title),p_storage_path,p_mime_type,p_file_size,p_milestone
  )
  returning id into v;

  if p_milestone is not null then
    insert into public.transaction_milestone_events(
      operation_id,milestone_code,event_type,actor_id,company_id,body,metadata
    ) values(
      p_operation,p_milestone,'document_linked',auth.uid(),c,'Aşamaya ortak belge bağlandı',
      jsonb_build_object('document_id',v,'title',trim(p_title))
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
  return v;
end $$;

-- Future transaction rooms automatically receive a module-specific milestone template.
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
    select x.company_id into cp
    from public.market_responses x
    where x.post_id=o.id and x.status='accepted'
    order by x.updated_at desc limit 1;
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

  perform public.ensure_transaction_milestones(o.id);
end $function$;

-- Backfill every existing transaction room.
do $$
declare x record;
begin
  for x in select operation_id from public.transaction_rooms loop
    perform public.ensure_transaction_milestones(x.operation_id);
  end loop;
end $$;

-- Guard transaction completion with the new milestone engine.
create or replace function public.complete_market_post(p_post uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare p public.market_posts; r public.transaction_rooms;
begin
  select * into p from public.market_posts where id=p_post for update;
  if p.id is null or p.status<>'matched'
     or not (public.is_admin() or public.is_company_member(p.company_id))
  then raise exception 'post cannot be completed'; end if;

  select * into r from public.transaction_rooms where operation_id=p_post for update;
  if r.operation_id is null or r.status<>'open' then raise exception 'open transaction room required'; end if;
  if not public.transaction_milestones_ready(p_post) then raise exception 'transaction milestones are not complete'; end if;

  update public.market_posts set status='completed' where id=p_post;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_completed','İşlem tamamlandı',
    'WEONDU İşlem Odası milestone akışı karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_post
  from public.company_members cm
  where cm.company_id in (r.owner_company_id,r.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_transaction_completed','transaction_room',p_post,
    jsonb_build_object('milestone_engine','v1'));
end $$;

create or replace function public.complete_rental_request(p_request uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare r public.rental_requests; room public.transaction_rooms;
begin
  select * into r from public.rental_requests where id=p_request for update;
  if r.id is null or r.status<>'returned'
     or not (public.is_admin() or public.is_company_member(r.company_id))
  then raise exception 'rental cannot be completed'; end if;

  select * into room from public.transaction_rooms where operation_id=p_request for update;
  if room.operation_id is null or room.status<>'open' then raise exception 'open transaction room required'; end if;
  if not public.transaction_milestones_ready(p_request) then raise exception 'transaction milestones are not complete'; end if;

  update public.rental_requests set status='completed' where id=p_request;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'rental_completed','Kiralama işlemi tamamlandı',
    'WEONDU Kirala milestone akışı karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_request
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'rental_transaction_completed','transaction_room',p_request,
    jsonb_build_object('milestone_engine','v1'));
end $$;

create or replace function public.complete_transfer_listing(p_listing uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare l public.transfer_listings; room public.transaction_rooms;
begin
  select * into l from public.transfer_listings where id=p_listing for update;
  if l.id is null or l.status<>'offer_accepted'
     or not (public.is_admin() or public.is_company_member(l.company_id))
  then raise exception 'listing cannot be completed'; end if;

  select * into room from public.transaction_rooms where operation_id=p_listing for update;
  if room.operation_id is null or room.status<>'open' then raise exception 'open transaction room required'; end if;
  if not public.transaction_milestones_ready(p_listing) then raise exception 'transaction milestones are not complete'; end if;

  update public.transfer_listings set status='completed' where id=p_listing;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'transfer_completed','Devir işlemi tamamlandı',
    'WEONDU Devir milestone akışı karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_listing
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transfer_transaction_completed','transaction_room',p_listing,
    jsonb_build_object('milestone_engine','v1'));
end $$;

create or replace function public.set_repair_status(p_request_id uuid,p_status public.request_status) returns void
language plpgsql security definer set search_path=public as $$
declare r public.repair_requests; j public.repair_jobs; t public.test_reports;
begin
 if not (public.operates_request(p_request_id) or public.is_admin()) then raise exception 'not authorized'; end if;
 select * into r from public.repair_requests where id=p_request_id for update;
 if p_status is null or not ((r.status='accepted' and p_status in ('in_transit','diagnosis'))
 or (r.status='in_transit' and p_status='diagnosis') or (r.status='repairing' and p_status='testing')
 or (r.status='testing' and p_status in ('repairing','return_transit','completed')) or (r.status='return_transit' and p_status='completed')) then raise exception 'invalid transition'; end if;
 select * into j from public.repair_jobs where request_id=p_request_id for update;
 if j.id is null then raise exception 'job required'; end if;
 if r.status='testing' and p_status='repairing' then
 select * into t from public.test_reports where job_id=j.id order by report_sequence desc limit 1;
 if t.id is null or t.result not in ('fail','conditional') then raise exception 'failed or conditional test required for rework'; end if;
 update public.repair_jobs set conditional_test_approved_id=null,conditional_test_approved_at=null,work_revision=work_revision+1 where id=j.id;
 end if;
 if p_status in ('testing','return_transit','completed') and (j.customer_approved_at is null or j.customer_approved_by is null or length(trim(coalesce(j.work_performed,'')))<5) then raise exception 'approval and work record required'; end if;
 if p_status in ('return_transit','completed') then
 select * into t from public.test_reports where job_id=j.id order by report_sequence desc limit 1;
 if t.id is null or t.work_revision<>j.work_revision or (t.result<>'pass' and not (t.result='conditional' and j.conditional_test_approved_id=t.id and j.conditional_test_approved_at is not null)) then raise exception 'latest passing or customer-approved conditional test required'; end if;
 end if;
 if p_status='completed' then
 if not public.transaction_milestones_ready(p_request_id) then raise exception 'transaction milestones are not complete'; end if;
 update public.repair_jobs set completed_at=clock_timestamp() where id=j.id;
 insert into public.warranties(job_id,starts_on,ends_on,terms)
 select j.id,current_date,(current_date+make_interval(months=>q.warranty_months))::date,'Kabul edilen servis teklifindeki garanti süresi esas alınır.' from public.quotes q where q.id=j.quote_id;
 perform public.refresh_provider_score(r.accepted_provider_id);
 end if;
 update public.repair_requests set status=p_status where id=p_request_id;
end $$;


revoke execute on function public.ensure_transaction_milestones(uuid),
  public.ensure_transaction_room(uuid) from public,anon,authenticated;

revoke execute on function public.transaction_milestones_ready(uuid),
  public.configure_transaction_milestone(uuid,text,timestamptz,text,boolean,boolean),
  public.confirm_transaction_milestone(uuid,text),
  public.revoke_transaction_milestone(uuid,text),
  public.register_transaction_room_document_v2(uuid,text,text,text,text,bigint,text)
from public,anon;

grant execute on function public.transaction_milestones_ready(uuid),
  public.configure_transaction_milestone(uuid,text,timestamptz,text,boolean,boolean),
  public.confirm_transaction_milestone(uuid,text),
  public.revoke_transaction_milestone(uuid,text),
  public.register_transaction_room_document_v2(uuid,text,text,text,text,bigint,text)
to authenticated;

revoke execute on function public.complete_market_post(uuid),
  public.complete_rental_request(uuid),
  public.complete_transfer_listing(uuid),
  public.set_repair_status(uuid,public.request_status)
from public,anon;

grant execute on function public.complete_market_post(uuid),
  public.complete_rental_request(uuid),
  public.complete_transfer_listing(uuid),
  public.set_repair_status(uuid,public.request_status)
to authenticated;

commit;
