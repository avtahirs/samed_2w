begin;

-- WEONDU Transaction Trust Gate
-- Provider-neutral compliance checks + live transaction risk assessment.

create table if not exists public.company_compliance_checks(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  check_type text not null,
  status text not null,
  source_mode text not null default 'manual',
  source_provider text not null default 'WEONDU',
  evidence_summary text,
  source_reference text,
  checked_at timestamptz not null default now(),
  expires_at timestamptz,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint company_compliance_check_type check(check_type in (
    'kyb_registration','sanctions_screening','beneficial_owner','signatory_authority',
    'tax_registry','adverse_media','bank_account','other'
  )),
  constraint company_compliance_check_status check(status in ('clear','review','blocked','expired')),
  constraint company_compliance_source_mode check(source_mode in ('manual','internal','public_registry','licensed_api','partner')),
  constraint company_compliance_source_provider_len check(char_length(source_provider) between 2 and 120),
  constraint company_compliance_evidence_len check(evidence_summary is null or char_length(evidence_summary)<=3000),
  constraint company_compliance_reference_len check(source_reference is null or char_length(source_reference)<=500),
  unique(company_id,check_type,source_provider)
);

create index if not exists company_compliance_checks_company_idx
  on public.company_compliance_checks(company_id,status,check_type,checked_at desc);
create index if not exists company_compliance_checks_expiry_idx
  on public.company_compliance_checks(expires_at)
  where expires_at is not null;

alter table public.company_compliance_checks enable row level security;

drop policy if exists company_compliance_checks_read on public.company_compliance_checks;
create policy company_compliance_checks_read on public.company_compliance_checks
for select to authenticated using(
  public.is_admin() or company_id=public.current_company_id()
);

revoke all on public.company_compliance_checks from anon,authenticated;
grant select on public.company_compliance_checks to authenticated;

create or replace function public.admin_upsert_company_compliance_check(
  p_check uuid,
  p_company uuid,
  p_check_type text,
  p_status text,
  p_source_mode text,
  p_source_provider text,
  p_evidence_summary text,
  p_source_reference text,
  p_checked_at timestamptz,
  p_expires_at timestamptz
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare v uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active)
    or p_check_type not in (
      'kyb_registration','sanctions_screening','beneficial_owner','signatory_authority',
      'tax_registry','adverse_media','bank_account','other'
    )
    or p_status not in ('clear','review','blocked','expired')
    or p_source_mode not in ('manual','internal','public_registry','licensed_api','partner')
    or char_length(trim(coalesce(p_source_provider,''))) not between 2 and 120
    or char_length(coalesce(p_evidence_summary,''))>3000
    or char_length(coalesce(p_source_reference,''))>500
    or (p_expires_at is not null and p_expires_at<=coalesce(p_checked_at,clock_timestamp()))
  then raise exception 'invalid compliance check'; end if;

  if p_check is null then
    insert into public.company_compliance_checks(
      company_id,check_type,status,source_mode,source_provider,evidence_summary,source_reference,
      checked_at,expires_at,created_by
    ) values(
      p_company,p_check_type,p_status,p_source_mode,trim(p_source_provider),
      nullif(trim(coalesce(p_evidence_summary,'')),''),
      nullif(trim(coalesce(p_source_reference,'')),''),
      coalesce(p_checked_at,clock_timestamp()),p_expires_at,auth.uid()
    )
    on conflict(company_id,check_type,source_provider) do update set
      status=excluded.status,
      source_mode=excluded.source_mode,
      evidence_summary=excluded.evidence_summary,
      source_reference=excluded.source_reference,
      checked_at=excluded.checked_at,
      expires_at=excluded.expires_at,
      updated_at=clock_timestamp()
    returning id into v;
  else
    update public.company_compliance_checks
    set company_id=p_company,
        check_type=p_check_type,
        status=p_status,
        source_mode=p_source_mode,
        source_provider=trim(p_source_provider),
        evidence_summary=nullif(trim(coalesce(p_evidence_summary,'')),''),
        source_reference=nullif(trim(coalesce(p_source_reference,'')),''),
        checked_at=coalesce(p_checked_at,clock_timestamp()),
        expires_at=p_expires_at,
        updated_at=clock_timestamp()
    where id=p_check
    returning id into v;
    if v is null then raise exception 'compliance check not found'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_compliance_check_upserted','company_compliance_check',v,
    jsonb_build_object('company_id',p_company,'check_type',p_check_type,'status',p_status,'source_provider',p_source_provider)
  );
  return v;
end $$;

create or replace function public.transaction_risk_context(p_operation uuid)
returns table(
  module_code text,
  amount numeric,
  currency text,
  high_value boolean,
  owner_company_id uuid,
  counterparty_company_id uuid
)
language plpgsql stable security definer
set search_path=public
as $$
declare r public.transaction_rooms; a numeric; cur text;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or (not public.can_access_transaction_room(p_operation) and not public.is_admin())
  then raise exception 'not authorized'; end if;

  if r.module_code='market' then
    select mt.amount,mt.currency into a,cur from public.market_accepted_terms mt where mt.post_id=p_operation;
  elsif r.module_code='rental' then
    select ro.daily_rate,'TRY'::text into a,cur
    from public.rental_requests rr
    join public.rental_offers ro on ro.request_id=rr.id and ro.status='accepted'
    where rr.id=p_operation limit 1;
  elsif r.module_code='transfer' then
    select coalesce(x.amount,tl.asking_price),coalesce(x.currency,tl.currency) into a,cur
    from public.transfer_listings tl
    join public.transfer_offers x on x.listing_id=tl.id and x.status='accepted'
    where tl.id=p_operation limit 1;
  elsif r.module_code='service' then
    select q.estimate_max,'TRY'::text into a,cur
    from public.repair_requests rr
    join public.quotes q on q.request_id=rr.id and q.status='accepted'
    where rr.id=p_operation limit 1;
  end if;

  return query select
    r.module_code,a,cur,
    case
      when a is null then false
      when cur='TRY' then a>=3000000
      when cur in ('USD','EUR','GBP') then a>=100000
      else false
    end,
    r.owner_company_id,r.counterparty_company_id;
end $$;

create or replace function public.company_compliance_status(p_company uuid,p_type text)
returns text
language sql stable security definer
set search_path=public
as $$
  select coalesce((
    select case
      when c.expires_at is not null and c.expires_at<=clock_timestamp() then 'expired'
      else c.status
    end
    from public.company_compliance_checks c
    where c.company_id=p_company and c.check_type=p_type
    order by
      case c.status when 'blocked' then 0 when 'review' then 1 when 'clear' then 2 else 3 end,
      c.checked_at desc
    limit 1
  ),'missing')
$$;

create or replace function public.transaction_trust_snapshot(p_operation uuid)
returns table(
  gate_status text,
  risk_level text,
  risk_score integer,
  high_value boolean,
  owner_company_id uuid,
  counterparty_company_id uuid,
  findings jsonb,
  checked_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  ctx record;
  score integer:=0;
  blockers integer:=0;
  reviews integer:=0;
  findings_json jsonb:='[]'::jsonb;
  cid uuid;
  cname text;
  cside text;
  st text;
  provider_status text;
  failed_categories integer;
  expired_docs integer;
  req text;
begin
  select * into ctx from public.transaction_risk_context(p_operation);
  if ctx.owner_company_id is null then raise exception 'transaction context unavailable'; end if;

  if ctx.high_value then
    score:=score+25;
    findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
      'code','high_value','severity','review','side','transaction',
      'label','Yüksek tutarlı işlem — genişletilmiş güven kontrolleri zorunlu','points',25
    ));
  end if;

  for cid,cside in
    select ctx.owner_company_id,'owner'
    union all
    select ctx.counterparty_company_id,'counterparty'
  loop
    select name into cname from public.companies where id=cid;

    -- Explicit adverse checks always block.
    for req in
      select unnest(array[
        'kyb_registration','sanctions_screening','beneficial_owner','signatory_authority',
        'tax_registry','adverse_media','bank_account'
      ]::text[])
    loop
      st:=public.company_compliance_status(cid,req);
      if st='blocked' then
        blockers:=blockers+1; score:=score+100;
        findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
          'code',req,'severity','block','side',cside,'company',cname,
          'label','Olumsuz uyum kontrolü: '||replace(req,'_',' '),'points',100
        ));
      elsif st='review' then
        reviews:=reviews+1; score:=score+35;
        findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
          'code',req,'severity','review','side',cside,'company',cname,
          'label','Manuel inceleme bekliyor: '||replace(req,'_',' '),'points',35
        ));
      end if;
    end loop;

    -- High-value transactions require a minimum KYB / sanctions / authority set.
    if ctx.high_value then
      foreach req in array array['kyb_registration','sanctions_screening','signatory_authority']
      loop
        st:=public.company_compliance_status(cid,req);
        if st in ('missing','expired') then
          blockers:=blockers+1; score:=score+30;
          findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
            'code',req,'severity','block','side',cside,'company',cname,
            'label',case when st='expired' then 'Süresi dolmuş zorunlu kontrol: ' else 'Eksik zorunlu kontrol: ' end||replace(req,'_',' '),
            'points',30
          ));
        end if;
      end loop;
    end if;

    select sp.verification_status into provider_status
    from public.service_providers sp where sp.company_id=cid limit 1;
    if provider_status in ('suspended','rejected') then
      blockers:=blockers+1; score:=score+80;
      findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
        'code','provider_verification','severity','block','side',cside,'company',cname,
        'label','Sağlayıcı doğrulama durumu işlem için uygun değil','points',80
      ));
    elsif provider_status='pending' then
      reviews:=reviews+1; score:=score+15;
      findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
        'code','provider_verification','severity','review','side',cside,'company',cname,
        'label','Sağlayıcı doğrulaması henüz tamamlanmamış','points',15
      ));
    end if;

    select count(*)::integer into expired_docs
    from public.service_providers sp
    join public.provider_documents d on d.provider_id=sp.id
    where sp.company_id=cid
      and d.status='approved'
      and d.expires_on is not null
      and d.expires_on<current_date;

    if expired_docs>0 then
      reviews:=reviews+1; score:=score+10;
      findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
        'code','expired_provider_documents','severity','review','side',cside,'company',cname,
        'label',expired_docs||' doğrulanmış belgenin süresi dolmuş','points',10
      ));
    end if;

    select count(*)::integer into failed_categories
    from public.company_category_verifications cv
    where cv.company_id=cid and cv.status='failed';
    if failed_categories>0 then
      reviews:=reviews+1; score:=score+15;
      findings_json:=findings_json||jsonb_build_array(jsonb_build_object(
        'code','failed_category_verification','severity','review','side',cside,'company',cname,
        'label','Başarısız kategori doğrulama kaydı mevcut','points',15
      ));
    end if;
  end loop;

  return query select
    case when blockers>0 then 'blocked' when reviews>0 then 'review' else 'clear' end,
    case when score>=80 then 'high' when score>=35 then 'medium' else 'low' end,
    least(score,100),
    ctx.high_value,
    ctx.owner_company_id,
    ctx.counterparty_company_id,
    findings_json,
    clock_timestamp();
end $$;

create or replace function public.transaction_trust_gate_ready(p_operation uuid)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare s record;
begin
  select * into s from public.transaction_trust_snapshot(p_operation);
  return s.gate_status<>'blocked';
end $$;


create or replace function public.transaction_pre_room_trust_check(
  p_operation uuid,p_module text,p_owner uuid,p_counterparty uuid
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  a numeric;
  cur text;
  high_value boolean:=false;
  cid uuid;
  req text;
  st text;
begin
  if p_owner is null or p_counterparty is null or p_owner=p_counterparty then
    raise exception 'invalid transaction parties';
  end if;

  if p_module='market' then
    select mt.amount,mt.currency into a,cur from public.market_accepted_terms mt where mt.post_id=p_operation;
  elsif p_module='rental' then
    select ro.daily_rate,'TRY'::text into a,cur
    from public.rental_requests rr
    join public.rental_offers ro on ro.request_id=rr.id and ro.status='accepted'
    where rr.id=p_operation limit 1;
  elsif p_module='transfer' then
    select coalesce(x.amount,tl.asking_price),coalesce(x.currency,tl.currency) into a,cur
    from public.transfer_listings tl
    join public.transfer_offers x on x.listing_id=tl.id and x.status='accepted'
    where tl.id=p_operation limit 1;
  elsif p_module='service' then
    select q.estimate_max,'TRY'::text into a,cur
    from public.repair_requests rr
    join public.quotes q on q.request_id=rr.id and q.status='accepted'
    where rr.id=p_operation limit 1;
  end if;

  high_value:=case
    when a is null then false
    when cur='TRY' then a>=3000000
    when cur in ('USD','EUR','GBP') then a>=100000
    else false
  end;

  foreach cid in array array[p_owner,p_counterparty]
  loop
    -- An explicit blocked compliance result always prevents a new transaction room.
    if exists(
      select 1 from public.company_compliance_checks c
      where c.company_id=cid
        and c.status='blocked'
        and (c.expires_at is null or c.expires_at>clock_timestamp())
    ) then
      raise exception 'transaction blocked by company compliance control';
    end if;

    -- High-value transactions require current KYB, sanctions and signatory authority checks.
    if high_value then
      foreach req in array array['kyb_registration','sanctions_screening','signatory_authority']
      loop
        st:=public.company_compliance_status(cid,req);
        if st<>'clear' then
          raise exception 'high-value transaction requires clear % control',req;
        end if;
      end loop;
    end if;
  end loop;
end $$;

create or replace function public.enforce_transaction_pre_room_trust()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  perform public.transaction_pre_room_trust_check(
    new.operation_id,new.module_code,new.owner_company_id,new.counterparty_company_id
  );
  return new;
end $$;

drop trigger if exists trg_transaction_pre_room_trust on public.transaction_rooms;
create trigger trg_transaction_pre_room_trust
before insert on public.transaction_rooms
for each row execute function public.enforce_transaction_pre_room_trust();

-- Completion now requires both milestone completion and a clear trust gate.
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
    )
    and public.transaction_trust_gate_ready(p_operation);
end $$;

-- Milestone confirmation must pass both company-internal approval and transaction trust gate.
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

  if not public.transaction_trust_gate_ready(p_operation)
  then raise exception 'transaction trust gate must be clear before milestone confirmation'; end if;

  if not public.internal_approval_gate_ready(p_operation,c,p_code)
  then raise exception 'internal company approval required before external milestone confirmation'; end if;

  select count(*)::integer into prior_incomplete
  from public.transaction_milestones x
  where x.operation_id=p_operation
    and x.sort_order<m.sort_order
    and x.is_required
    and x.completed_at is null;

  if prior_incomplete<>0 then raise exception 'previous required milestone must be completed first'; end if;

  if m.document_required and not exists(
    select 1 from public.transaction_room_documents d
    where d.operation_id=p_operation and d.milestone_code=p_code and d.layer='shared'
  ) then raise exception 'shared milestone document required'; end if;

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

create or replace function public.my_company_compliance_summary()
returns table(
  check_type text,status text,source_provider text,checked_at timestamptz,expires_at timestamptz,evidence_summary text
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  return query
  select x.check_type,
    case when x.expires_at is not null and x.expires_at<=clock_timestamp() then 'expired' else x.status end,
    x.source_provider,x.checked_at,x.expires_at,x.evidence_summary
  from public.company_compliance_checks x
  where x.company_id=c
  order by x.check_type,x.checked_at desc;
end $$;

revoke execute on function public.admin_upsert_company_compliance_check(uuid,uuid,text,text,text,text,text,text,timestamptz,timestamptz),
  public.transaction_risk_context(uuid),
  public.company_compliance_status(uuid,text),
  public.transaction_trust_snapshot(uuid),
  public.transaction_trust_gate_ready(uuid),
  public.transaction_pre_room_trust_check(uuid,text,uuid,uuid),
  public.my_company_compliance_summary()
from public,anon;

grant execute on function public.transaction_risk_context(uuid),
  public.transaction_trust_snapshot(uuid),
  public.transaction_trust_gate_ready(uuid),
  public.my_company_compliance_summary()
to authenticated;

grant execute on function public.admin_upsert_company_compliance_check(uuid,uuid,text,text,text,text,text,text,timestamptz,timestamptz)
to authenticated;

revoke execute on function public.company_compliance_status(uuid,text) from authenticated;

commit;
