begin;

-- WEONDU Financial Authority / Spend & Signature Matrix

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('finance.authority_manage','Parasal Yetki Matrisini Yönet','Şirket üyelerinin işlem, onay ve kapanış parasal limitlerini yönetebilir.','finance',170)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','finance.authority_manage')
on conflict do nothing;

create table if not exists public.company_financial_authority_settings(
  company_id uuid primary key references public.companies(id) on delete cascade,
  enabled boolean not null default false,
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.company_member_financial_authorities(
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  action_code text not null,
  currency text not null,
  max_amount numeric(18,2),
  is_unlimited boolean not null default false,
  updated_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now(),
  primary key(company_id,user_id,action_code,currency),
  foreign key(company_id,user_id) references public.company_members(company_id,user_id) on delete cascade,
  constraint financial_authority_action check(action_code in (
    'trade_accept',
    'approval_manager',
    'approval_budget',
    'approval_legal',
    'approval_final',
    'milestone_confirm',
    'transaction_complete'
  )),
  constraint financial_authority_currency check(currency in ('TRY','USD','EUR','GBP')),
  constraint financial_authority_limit check(
    (is_unlimited and max_amount is null)
    or (not is_unlimited and max_amount is not null and max_amount>0)
  )
);

create index if not exists company_financial_authority_user_idx
  on public.company_member_financial_authorities(company_id,user_id,action_code,currency);

create table if not exists public.transaction_financial_authority_controls(
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  required boolean not null,
  captured_at timestamptz not null default now(),
  primary key(operation_id,company_id)
);

create index if not exists transaction_financial_authority_controls_company_idx
  on public.transaction_financial_authority_controls(company_id,required,captured_at desc);


alter table public.company_financial_authority_settings enable row level security;
alter table public.company_member_financial_authorities enable row level security;
alter table public.transaction_financial_authority_controls enable row level security;

drop policy if exists company_financial_authority_settings_read on public.company_financial_authority_settings;
create policy company_financial_authority_settings_read on public.company_financial_authority_settings
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('finance.authority_manage')
  )
);

drop policy if exists company_member_financial_authorities_read on public.company_member_financial_authorities;
create policy company_member_financial_authorities_read on public.company_member_financial_authorities
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('finance.authority_manage')
  )
);

drop policy if exists transaction_financial_authority_controls_read on public.transaction_financial_authority_controls;
create policy transaction_financial_authority_controls_read on public.transaction_financial_authority_controls
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.can_access_transaction_room(operation_id)
  )
);


revoke all on public.company_financial_authority_settings,public.company_member_financial_authorities,
  public.transaction_financial_authority_controls
from anon,authenticated;
grant select on public.company_financial_authority_settings,public.company_member_financial_authorities,
  public.transaction_financial_authority_controls
to authenticated;

create or replace function public.company_financial_authority_enabled(p_company uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select coalesce((
    select s.enabled from public.company_financial_authority_settings s where s.company_id=p_company
  ),false)
$$;


create or replace function public.capture_transaction_financial_authority_control()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  insert into public.transaction_financial_authority_controls(operation_id,company_id,required,captured_at)
  values(
    new.operation_id,new.owner_company_id,
    public.company_financial_authority_enabled(new.owner_company_id),clock_timestamp()
  )
  on conflict(operation_id,company_id) do nothing;

  insert into public.transaction_financial_authority_controls(operation_id,company_id,required,captured_at)
  values(
    new.operation_id,new.counterparty_company_id,
    public.company_financial_authority_enabled(new.counterparty_company_id),clock_timestamp()
  )
  on conflict(operation_id,company_id) do nothing;

  return new;
end $$;

drop trigger if exists trg_capture_transaction_financial_authority on public.transaction_rooms;
create trigger trg_capture_transaction_financial_authority
after insert on public.transaction_rooms
for each row execute function public.capture_transaction_financial_authority_control();

-- Existing open rooms keep the matrix status in force at migration time.
insert into public.transaction_financial_authority_controls(operation_id,company_id,required,captured_at)
select r.operation_id,r.owner_company_id,public.company_financial_authority_enabled(r.owner_company_id),clock_timestamp()
from public.transaction_rooms r
where r.status='open'
on conflict(operation_id,company_id) do nothing;

insert into public.transaction_financial_authority_controls(operation_id,company_id,required,captured_at)
select r.operation_id,r.counterparty_company_id,public.company_financial_authority_enabled(r.counterparty_company_id),clock_timestamp()
from public.transaction_rooms r
where r.status='open'
on conflict(operation_id,company_id) do nothing;

create or replace function public.company_user_financial_authorized(
  p_company uuid,
  p_user uuid,
  p_action text,
  p_amount numeric,
  p_currency text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare a public.company_member_financial_authorities;
begin
  if public.is_admin() then return true; end if;
  if p_company is null or p_user is null then return false; end if;
  if not exists(
    select 1 from public.company_members cm
    where cm.company_id=p_company and cm.user_id=p_user
  ) then return false; end if;

  if not public.company_financial_authority_enabled(p_company) then return true; end if;

  -- Non-priced interest / non-financial decisions remain governed by functional permissions.
  if p_amount is null then return true; end if;
  if p_amount<=0 or p_currency not in ('TRY','USD','EUR','GBP') then return false; end if;

  select * into a
  from public.company_member_financial_authorities x
  where x.company_id=p_company
    and x.user_id=p_user
    and x.action_code=p_action
    and x.currency=p_currency;

  if a.user_id is null then return false; end if;
  if a.is_unlimited then return true; end if;
  return a.max_amount is not null and p_amount<=a.max_amount;
end $$;


create or replace function public.company_user_operation_financial_authorized(
  p_operation uuid,
  p_company uuid,
  p_user uuid,
  p_action text,
  p_amount numeric,
  p_currency text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare required_control boolean;
begin
  if public.is_admin() then return true; end if;

  select c.required into required_control
  from public.transaction_financial_authority_controls c
  where c.operation_id=p_operation and c.company_id=p_company;

  required_control:=coalesce(required_control,public.company_financial_authority_enabled(p_company));
  if required_control=false then return true; end if;

  if p_amount is null then return true; end if;
  if p_amount<=0 or p_currency not in ('TRY','USD','EUR','GBP') then return false; end if;

  return exists(
    select 1
    from public.company_member_financial_authorities a
    join public.company_members cm
      on cm.company_id=a.company_id and cm.user_id=a.user_id
    where a.company_id=p_company
      and a.user_id=p_user
      and a.action_code=p_action
      and a.currency=p_currency
      and (a.is_unlimited or (a.max_amount is not null and p_amount<=a.max_amount))
  );
end $$;

create or replace function public.transaction_financial_context(p_operation uuid)
returns table(amount numeric,currency text,module_code text)
language plpgsql stable security definer
set search_path=public
as $$
declare r public.transaction_rooms;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null then raise exception 'transaction not found'; end if;

  if r.module_code='market' then
    return query
    select mt.amount,mt.currency,r.module_code
    from public.market_accepted_terms mt where mt.post_id=p_operation limit 1;
  elsif r.module_code='service' then
    return query
    select q.estimate_max,'TRY'::text,r.module_code
    from public.repair_requests rr
    join public.quotes q on q.request_id=rr.id and q.status='accepted'
    where rr.id=p_operation limit 1;
  elsif r.module_code='rental' then
    return query
    select
      (ro.daily_rate * rr.quantity * ((rr.ends_on-rr.starts_on)+1) + ro.deposit + ro.delivery_fee)::numeric,
      'TRY'::text,
      r.module_code
    from public.rental_requests rr
    join public.rental_offers ro on ro.request_id=rr.id and ro.status='accepted'
    where rr.id=p_operation limit 1;
  elsif r.module_code='transfer' then
    return query
    select coalesce(o.amount,l.asking_price),coalesce(o.currency,l.currency),r.module_code
    from public.transfer_listings l
    join public.transfer_offers o on o.listing_id=l.id and o.status='accepted'
    where l.id=p_operation limit 1;
  else
    return query select null::numeric,null::text,r.module_code;
  end if;
end $$;

create or replace function public.current_user_financial_authority_for_operation(
  p_operation uuid
) returns table(
  amount numeric,
  currency text,
  matrix_enabled boolean,
  trade_accept boolean,
  milestone_confirm boolean,
  transaction_complete boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  c uuid;
  ctx record;
begin
  c:=public.current_company_id();
  if c is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  select * into ctx from public.transaction_financial_context(p_operation);
  return query select
    ctx.amount,
    ctx.currency,
    coalesce((select x.required from public.transaction_financial_authority_controls x where x.operation_id=p_operation and x.company_id=c),false),
    public.company_user_operation_financial_authorized(p_operation,c,auth.uid(),'trade_accept',ctx.amount,ctx.currency),
    public.company_user_operation_financial_authorized(p_operation,c,auth.uid(),'milestone_confirm',ctx.amount,ctx.currency),
    public.company_user_operation_financial_authorized(p_operation,c,auth.uid(),'transaction_complete',ctx.amount,ctx.currency);
end $$;


create or replace function public.financial_authority_candidates_for_operation(
  p_operation uuid,
  p_action text
) returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text,
  currency text,
  max_amount numeric,
  is_unlimited boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  c uuid;
  ctx record;
  required_permission text;
begin
  c:=public.current_company_id();
  if c is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  required_permission:=case p_action
    when 'trade_accept' then 'trade.accept'
    when 'approval_manager' then 'approval.manager'
    when 'approval_budget' then 'approval.budget'
    when 'approval_legal' then 'approval.legal'
    when 'approval_final' then 'approval.final'
    when 'milestone_confirm' then 'transaction.confirm'
    when 'transaction_complete' then 'transaction.confirm'
    else null
  end;
  if required_permission is null then raise exception 'invalid authority action'; end if;

  select * into ctx from public.transaction_financial_context(p_operation);

  return query
  select
    cm.user_id,p.full_name,p.job_title,cm.member_role,
    a.currency,a.max_amount,a.is_unlimited
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id and p.is_active
  left join public.company_member_financial_authorities a
    on a.company_id=cm.company_id
   and a.user_id=cm.user_id
   and a.action_code=p_action
   and a.currency=ctx.currency
  where cm.company_id=c
    and public.company_user_has_permission(c,cm.user_id,required_permission)
    and public.company_user_operation_financial_authorized(
      p_operation,c,cm.user_id,p_action,ctx.amount,ctx.currency
    )
  order by
    case when a.is_unlimited then 0 else 1 end,
    a.max_amount desc nulls last,
    coalesce(p.full_name,'');
end $$;

create or replace function public.company_financial_authority_snapshot()
returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text,
  action_code text,
  currency text,
  max_amount numeric,
  is_unlimited boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('finance.authority_manage')
  then raise exception 'not authorized'; end if;

  return query
  select
    cm.user_id,p.full_name,p.job_title,cm.member_role,
    a.action_code,a.currency,a.max_amount,a.is_unlimited
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  left join public.company_member_financial_authorities a
    on a.company_id=cm.company_id and a.user_id=cm.user_id
  where cm.company_id=c and p.is_active
  order by
    case when cm.member_role in ('company_admin','provider_admin') then 0 else 1 end,
    coalesce(p.full_name,''),
    a.action_code,a.currency;
end $$;

create or replace function public.save_company_financial_authority(
  p_user uuid,
  p_action text,
  p_currency text,
  p_max_amount numeric,
  p_unlimited boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('finance.authority_manage')
  then raise exception 'not authorized'; end if;

  if not exists(
    select 1 from public.company_members cm
    join public.profiles p on p.id=cm.user_id
    where cm.company_id=c and cm.user_id=p_user and p.is_active
  ) then raise exception 'company member not found'; end if;

  if p_action not in (
    'trade_accept','approval_manager','approval_budget','approval_legal',
    'approval_final','milestone_confirm','transaction_complete'
  )
    or p_currency not in ('TRY','USD','EUR','GBP')
    or (
      coalesce(p_unlimited,false)=false
      and (p_max_amount is null or p_max_amount<=0)
    )
  then raise exception 'invalid financial authority'; end if;

  insert into public.company_member_financial_authorities(
    company_id,user_id,action_code,currency,max_amount,is_unlimited,updated_by,updated_at
  ) values(
    c,p_user,p_action,p_currency,
    case when coalesce(p_unlimited,false) then null else p_max_amount end,
    coalesce(p_unlimited,false),auth.uid(),clock_timestamp()
  )
  on conflict(company_id,user_id,action_code,currency) do update set
    max_amount=excluded.max_amount,
    is_unlimited=excluded.is_unlimited,
    updated_by=auth.uid(),
    updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'financial_authority_saved','company',c,
    jsonb_build_object(
      'user_id',p_user,'authority_action',p_action,'currency',p_currency,
      'max_amount',case when coalesce(p_unlimited,false) then null else p_max_amount end,
      'unlimited',coalesce(p_unlimited,false)
    )
  );
end $$;

create or replace function public.remove_company_financial_authority(
  p_user uuid,p_action text,p_currency text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('finance.authority_manage')
  then raise exception 'not authorized'; end if;

  delete from public.company_member_financial_authorities
  where company_id=c and user_id=p_user and action_code=p_action and currency=p_currency;
  if not found then raise exception 'financial authority not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'financial_authority_removed','company',c,
    jsonb_build_object('user_id',p_user,'authority_action',p_action,'currency',p_currency)
  );
end $$;

create or replace function public.set_company_financial_authority_enabled(p_enabled boolean)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  missing_core text[];
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('finance.authority_manage')
  then raise exception 'not authorized'; end if;

  if p_enabled then
    select coalesce(array_agg(x.action_code),'{}'::text[]) into missing_core
    from (values ('trade_accept'::text),('milestone_confirm'::text),('transaction_complete'::text)) x(action_code)
    where not exists(
      select 1
      from public.company_member_financial_authorities a
      join public.company_members cm
        on cm.company_id=a.company_id and cm.user_id=a.user_id
      where a.company_id=c and a.action_code=x.action_code
    );

    if cardinality(missing_core)>0 then
      raise exception 'core financial authority coverage missing: %',array_to_string(missing_core,', ');
    end if;
  end if;

  insert into public.company_financial_authority_settings(company_id,enabled,updated_by,updated_at)
  values(c,p_enabled,auth.uid(),clock_timestamp())
  on conflict(company_id) do update set
    enabled=excluded.enabled,updated_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'financial_authority_matrix_status_changed','company',c,
    jsonb_build_object('enabled',p_enabled)
  );
end $$;

-- Market offer acceptance: functional authority + financial ceiling.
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
  accepted_amount numeric;
  accepted_currency text;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' then raise exception 'response not available'; end if;

  select * into p from public.market_posts where id=r.post_id for update;
  if p.id is null or p.status<>'active'
    or not public.is_company_member(p.company_id)
    or not public.current_company_has_permission('trade.accept')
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
    accepted_amount:=coalesce(rev.amount,r.amount);
    accepted_currency:=coalesce(rev.currency,r.currency);
  else
    phase:='interest';
    accepted_amount:=null;
    accepted_currency:=null;
  end if;

  if not public.company_user_financial_authorized(
    p.company_id,auth.uid(),'trade_accept',accepted_amount,accepted_currency
  ) then raise exception 'financial authority limit exceeded for trade acceptance'; end if;

  insert into public.market_accepted_terms(
    post_id,response_id,owner_company_id,counterparty_company_id,response_kind,source_phase,
    amount,currency,lead_time_days,note,accepted_by,accepted_at
  ) values(
    p.id,r.id,p.company_id,r.company_id,r.response_kind,phase,
    accepted_amount,accepted_currency,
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
      'response_id',r.id,'counterparty_company_id',r.company_id,'source_phase',phase,
      'amount',accepted_amount,'currency',accepted_currency
    )
  );
end $$;

-- Service acceptance.
create or replace function public.accept_quote(p_quote_id uuid) returns uuid
language plpgsql security definer set search_path=public as $$
declare q public.quotes; r public.repair_requests; rid uuid;
begin
  select request_id into rid from public.quotes where id=p_quote_id;
  if rid is null or not public.owns_request(rid) then raise exception 'not authorized'; end if;

  select * into r from public.repair_requests where id=rid for update;
  select * into q from public.quotes where id=p_quote_id for update;

  if r.status not in ('open','quotes_received') or q.status<>'submitted'
  then raise exception 'quote cannot be accepted'; end if;

  if not exists(
    select 1 from public.request_matches
    where request_id=rid and provider_id=q.provider_id and status='quoted'
  ) or not public.provider_is_eligible(q.provider_id)
  then raise exception 'provider unavailable'; end if;

  if not public.current_company_has_permission('trade.accept')
  then raise exception 'trade.accept permission required'; end if;

  if not public.company_user_financial_authorized(
    r.company_id,auth.uid(),'trade_accept',q.estimate_max,'TRY'
  ) then raise exception 'financial authority limit exceeded for service quote acceptance'; end if;

  update public.quotes
  set status=case when id=q.id then 'accepted' else 'rejected' end
  where request_id=rid and status='submitted';

  update public.request_matches
  set status='expired'
  where request_id=rid and provider_id<>q.provider_id and status<>'declined';

  update public.repair_requests
  set status='accepted',accepted_provider_id=q.provider_id
  where id=rid;

  insert into public.repair_jobs(request_id,quote_id)
  values(rid,q.id);

  return rid;
end $$;

-- Rental acceptance uses full expected commercial exposure, not only daily rate.
create or replace function public.accept_rental_offer(p_offer uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  o public.rental_offers;
  r public.rental_requests;
  exposure numeric;
begin
  select * into o from public.rental_offers where id=p_offer for update;
  if o.id is null or o.status<>'submitted' then raise exception 'offer not available'; end if;
  select * into r from public.rental_requests where id=o.request_id for update;
  if r.id is null or r.status not in ('open','offered')
     or not public.is_company_member(r.company_id)
     or not public.current_company_has_permission('trade.accept')
  then raise exception 'not authorized'; end if;

  exposure:=(o.daily_rate*r.quantity*((r.ends_on-r.starts_on)+1))+o.deposit+o.delivery_fee;
  if not public.company_user_financial_authorized(
    r.company_id,auth.uid(),'trade_accept',exposure,'TRY'
  ) then raise exception 'financial authority limit exceeded for rental acceptance'; end if;

  update public.rental_offers
  set status=case when id=o.id then 'accepted' else 'rejected' end,updated_at=clock_timestamp()
  where request_id=r.id and status='submitted';
  update public.rental_requests set status='accepted',accepted_provider_id=o.provider_id where id=r.id;
end $$;

-- Transfer acceptance.
create or replace function public.accept_transfer_offer(p_offer uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  o public.transfer_offers;
  l public.transfer_listings;
  exposure numeric;
  exposure_currency text;
begin
  select * into o from public.transfer_offers where id=p_offer for update;
  if o.id is null or o.status<>'submitted' then raise exception 'offer not available'; end if;
  select * into l from public.transfer_listings where id=o.listing_id for update;
  if l.id is null or l.status<>'published'
     or not public.is_company_member(l.company_id)
     or not public.current_company_has_permission('trade.accept')
  then raise exception 'not authorized'; end if;

  exposure:=coalesce(o.amount,l.asking_price);
  exposure_currency:=coalesce(o.currency,l.currency);
  if not public.company_user_financial_authorized(
    l.company_id,auth.uid(),'trade_accept',exposure,exposure_currency
  ) then raise exception 'financial authority limit exceeded for transfer acceptance'; end if;

  update public.transfer_offers
  set status=case when id=o.id then 'accepted' else 'rejected' end,updated_at=clock_timestamp()
  where listing_id=l.id and status='submitted';
  update public.transfer_listings set status='offer_accepted' where id=l.id;
end $$;

-- Internal approval decisions have separate monetary ceilings per approval role.
create or replace function public.decide_transaction_internal_approval_step(
  p_chain uuid,
  p_decision text,
  p_comment text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c public.transaction_internal_approval_chains;
  s public.transaction_internal_approval_steps;
  next_step public.transaction_internal_approval_steps;
  required_permission text;
  authority_action text;
  ctx record;
begin
  select * into c from public.transaction_internal_approval_chains where id=p_chain for update;
  if c.id is null or c.status<>'pending' or c.company_id<>public.current_company_id()
  then raise exception 'approval chain not available'; end if;

  if p_decision not in ('approve','reject')
    or char_length(coalesce(p_comment,''))>3000
    or (p_decision='reject' and char_length(trim(coalesce(p_comment,'')))<5)
  then raise exception 'invalid approval decision'; end if;

  select * into s
  from public.transaction_internal_approval_steps
  where chain_id=p_chain and status='pending'
  order by sort_order
  limit 1
  for update;

  if s.id is null then raise exception 'no pending approval step'; end if;
  if s.approver_user_id<>auth.uid() then raise exception 'not assigned approver'; end if;

  required_permission:=case s.step_code
    when 'manager' then 'approval.manager'
    when 'budget_owner' then 'approval.budget'
    when 'legal_compliance' then 'approval.legal'
    when 'final_authority' then 'approval.final'
    else null
  end;
  authority_action:=case s.step_code
    when 'manager' then 'approval_manager'
    when 'budget_owner' then 'approval_budget'
    when 'legal_compliance' then 'approval_legal'
    when 'final_authority' then 'approval_final'
    else null
  end;

  if required_permission is not null
     and not public.company_user_has_permission(c.company_id,auth.uid(),required_permission)
  then raise exception 'approval authority is no longer valid'; end if;

  if p_decision='approve' and authority_action is not null then
    select * into ctx from public.transaction_financial_context(c.operation_id);
    if not public.company_user_operation_financial_authorized(
      c.operation_id,c.company_id,auth.uid(),authority_action,ctx.amount,ctx.currency
    ) then raise exception 'financial authority limit exceeded for internal approval'; end if;
  end if;

  if p_decision='approve' then
    update public.transaction_internal_approval_steps
    set status='approved',
        decision_comment=nullif(trim(coalesce(p_comment,'')),''),
        decided_at=clock_timestamp(),
        updated_at=clock_timestamp()
    where id=s.id;

    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,step_id,event_type,actor_id,body
    ) values(
      c.id,c.operation_id,c.company_id,s.id,'step_approved',auth.uid(),s.title||' onaylandı.'
    );

    select * into next_step
    from public.transaction_internal_approval_steps
    where chain_id=c.id and status='pending'
    order by sort_order
    limit 1;

    if next_step.id is null then
      update public.transaction_internal_approval_chains
      set status='approved',completed_at=clock_timestamp(),updated_at=clock_timestamp()
      where id=c.id;

      insert into public.transaction_internal_approval_events(
        chain_id,operation_id,company_id,event_type,actor_id,body
      ) values(
        c.id,c.operation_id,c.company_id,'chain_approved',auth.uid(),
        'Kurum içi onay zinciri tamamlandı.'
      );

      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      select distinct cm.user_id,'internal_approval_completed','Kurum içi onay tamamlandı',
        c.title||' tamamlandı. Bağlı dış işlem aşaması artık ilerleyebilir.',
        'transaction_room',c.operation_id
      from public.company_members cm
      where cm.company_id=c.company_id
        and cm.user_id<>auth.uid()
        and (cm.user_id=c.created_by or cm.member_role in ('company_admin','provider_admin'));
    elsif next_step.approver_user_id<>auth.uid() then
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      values(
        next_step.approver_user_id,'internal_approval_required','Kurum içi onayınız bekleniyor',
        c.title||' için sıranız geldi: '||next_step.title||'.',
        'transaction_room',c.operation_id
      );
    end if;
  else
    update public.transaction_internal_approval_steps
    set status='rejected',
        decision_comment=trim(p_comment),
        decided_at=clock_timestamp(),
        updated_at=clock_timestamp()
    where id=s.id;

    update public.transaction_internal_approval_chains
    set status='rejected',completed_at=null,updated_at=clock_timestamp()
    where id=c.id;

    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,step_id,event_type,actor_id,body
    ) values(
      c.id,c.operation_id,c.company_id,s.id,'step_rejected',auth.uid(),s.title||' reddedildi: '||trim(p_comment)
    );

    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,event_type,actor_id,body
    ) values(
      c.id,c.operation_id,c.company_id,'chain_rejected',auth.uid(),
      'Kurum içi onay zinciri reddedildi ve dış aşama kilitli kaldı.'
    );

    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select distinct cm.user_id,'internal_approval_rejected','Kurum içi onay reddedildi',
      c.title||' reddedildi. Gerekçe: '||trim(p_comment),
      'transaction_room',c.operation_id
    from public.company_members cm
    where cm.company_id=c.company_id
      and cm.user_id<>auth.uid()
      and (cm.user_id=c.created_by or cm.member_role in ('company_admin','provider_admin'));
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=c.operation_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'internal_approval_step_decided','internal_approval_chain',c.id,
    jsonb_build_object(
      'step_id',s.id,'step_code',s.step_code,'decision',p_decision,'revision',c.revision,
      'financial_authority_action',authority_action
    )
  );
end $$;

-- Milestone confirmation ceiling.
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
  ctx record;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.confirm')
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  select * into ctx from public.transaction_financial_context(p_operation);
  if not public.company_user_operation_financial_authorized(
    p_operation,c,auth.uid(),'milestone_confirm',ctx.amount,ctx.currency
  ) then raise exception 'financial authority limit exceeded for milestone confirmation'; end if;

  if not public.transaction_trust_gate_ready(p_operation)
  then raise exception 'transaction trust gate must be clear before milestone confirmation'; end if;

  if not public.transaction_policy_gate_ready(p_operation,c,p_code)
  then raise exception 'company transaction policy requirements are not satisfied'; end if;

  if not public.internal_approval_gate_ready(p_operation,c,p_code)
  then raise exception 'internal company approval required before external milestone confirmation'; end if;

  select count(*)::integer into prior_incomplete
  from public.transaction_milestones x
  where x.operation_id=p_operation and x.sort_order<m.sort_order and x.is_required and x.completed_at is null;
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
      m.title||' aşaması iki taraflı onayla tamamlandı.','transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id) and cm.user_id<>auth.uid();
  else
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'milestone_confirmation_needed','Aşama onayınız bekleniyor',
      m.title||' aşamasında karşı tarafın onayı kaydedildi. İnceleyip onaylayabilirsiniz.',
      'transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id) and cm.company_id<>c;
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

-- Transaction closeout ceiling.
create or replace function public.complete_market_post(p_post uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  p public.market_posts;
  r public.transaction_rooms;
  incomplete_count integer;
  ctx record;
begin
  select * into p from public.market_posts where id=p_post for update;
  if p.id is null or p.status<>'matched'
     or not public.is_company_member(p.company_id)
     or not public.current_company_has_permission('transaction.confirm')
  then raise exception 'post cannot be completed'; end if;

  select * into r from public.transaction_rooms where operation_id=p_post for update;
  if r.operation_id is null or r.status<>'open' then raise exception 'open transaction room required'; end if;

  select * into ctx from public.transaction_financial_context(p_post);
  if not public.company_user_operation_financial_authorized(
    p_post,p.company_id,auth.uid(),'transaction_complete',ctx.amount,ctx.currency
  ) then raise exception 'financial authority limit exceeded for transaction completion'; end if;

  select count(*)::integer into incomplete_count
  from public.transaction_milestones m
  where m.operation_id=p_post and m.is_required and m.completed_at is null;
  if incomplete_count<>0 then raise exception 'transaction milestone checklist is not complete'; end if;

  update public.market_posts set status='completed' where id=p_post;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_completed','İşlem tamamlandı',
    'WEONDU İşlem Odası kilometre taşları karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_post
  from public.company_members cm
  where cm.company_id in (r.owner_company_id,r.counterparty_company_id) and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_transaction_completed','transaction_room',p_post,
    jsonb_build_object('owner_company_id',r.owner_company_id,'counterparty_company_id',r.counterparty_company_id));
end $$;

create or replace function public.complete_rental_request(p_request uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  req public.rental_requests;
  room public.transaction_rooms;
  incomplete_count integer;
  ctx record;
begin
  select * into req from public.rental_requests where id=p_request for update;
  if req.id is null or req.status<>'returned'
     or not public.is_company_member(req.company_id)
     or not public.current_company_has_permission('transaction.confirm')
  then raise exception 'rental cannot be completed'; end if;

  select * into room from public.transaction_rooms where operation_id=p_request for update;
  if room.operation_id is null or room.status<>'open' then raise exception 'open transaction room required'; end if;

  select * into ctx from public.transaction_financial_context(p_request);
  if not public.company_user_operation_financial_authorized(
    p_request,req.company_id,auth.uid(),'transaction_complete',ctx.amount,ctx.currency
  ) then raise exception 'financial authority limit exceeded for transaction completion'; end if;

  select count(*)::integer into incomplete_count
  from public.transaction_milestones m
  where m.operation_id=p_request and m.is_required and m.completed_at is null;
  if incomplete_count<>0 then raise exception 'transaction milestone checklist is not complete'; end if;

  update public.rental_requests set status='completed' where id=p_request;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'rental_completed','Kiralama işlemi tamamlandı',
    'WEONDU Kirala kilometre taşları karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_request
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id) and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'rental_transaction_completed','transaction_room',p_request,
    jsonb_build_object('owner_company_id',room.owner_company_id,'counterparty_company_id',room.counterparty_company_id));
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
  ctx record;
begin
  select * into l from public.transfer_listings where id=p_listing for update;
  if l.id is null or l.status<>'offer_accepted'
     or not public.is_company_member(l.company_id)
     or not public.current_company_has_permission('transaction.confirm')
  then raise exception 'listing cannot be completed'; end if;

  select * into room from public.transaction_rooms where operation_id=p_listing for update;
  if room.operation_id is null or room.status<>'open' then raise exception 'open transaction room required'; end if;

  select * into ctx from public.transaction_financial_context(p_listing);
  if not public.company_user_operation_financial_authorized(
    p_listing,l.company_id,auth.uid(),'transaction_complete',ctx.amount,ctx.currency
  ) then raise exception 'financial authority limit exceeded for transaction completion'; end if;

  select count(*)::integer into incomplete_count
  from public.transaction_milestones m
  where m.operation_id=p_listing and m.is_required and m.completed_at is null;
  if incomplete_count<>0 then raise exception 'transaction milestone checklist is not complete'; end if;

  update public.transfer_listings set status='completed' where id=p_listing;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'transfer_completed','Devir işlemi tamamlandı',
    'WEONDU Devir kilometre taşları karşılıklı tamamlandı ve işlem kapatıldı.',
    'transaction_room',p_listing
  from public.company_members cm
  where cm.company_id in (room.owner_company_id,room.counterparty_company_id) and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transfer_transaction_completed','transaction_room',p_listing,
    jsonb_build_object('owner_company_id',room.owner_company_id,'counterparty_company_id',room.counterparty_company_id));
end $$;

-- Service provider completion also obeys the provider company's closeout authority when the matrix is enabled.
create or replace function public.set_repair_status(
  p_request_id uuid,p_status public.request_status
) returns void
language plpgsql security definer set search_path=public as $$
declare
  r public.repair_requests;
  j public.repair_jobs;
  t public.test_reports;
  q public.quotes;
  provider_company uuid;
begin
  if not (public.operates_request(p_request_id) or public.is_admin())
  then raise exception 'not authorized'; end if;

  select * into r from public.repair_requests where id=p_request_id for update;

  if p_status is null or not (
    (r.status='accepted' and p_status in ('in_transit','diagnosis'))
    or (r.status='in_transit' and p_status='diagnosis')
    or (r.status='repairing' and p_status='testing')
    or (r.status='testing' and p_status in ('repairing','return_transit','completed'))
    or (r.status='return_transit' and p_status='completed')
  ) then raise exception 'invalid transition'; end if;

  select * into j from public.repair_jobs where request_id=p_request_id for update;
  if j.id is null then raise exception 'job required'; end if;

  if r.status='testing' and p_status='repairing' then
    select * into t
    from public.test_reports
    where job_id=j.id
    order by report_sequence desc
    limit 1;

    if t.id is null or t.result not in ('fail','conditional')
    then raise exception 'failed or conditional test required for rework'; end if;

    update public.repair_jobs
    set conditional_test_approved_id=null,
        conditional_test_approved_at=null,
        work_revision=work_revision+1
    where id=j.id;
  end if;

  if p_status in ('testing','return_transit','completed')
     and (
       j.customer_approved_at is null
       or j.customer_approved_by is null
       or length(trim(coalesce(j.work_performed,'')))<5
     )
  then raise exception 'approval and work record required'; end if;

  if p_status in ('return_transit','completed') then
    select * into t
    from public.test_reports
    where job_id=j.id
    order by report_sequence desc
    limit 1;

    if t.id is null
       or t.work_revision<>j.work_revision
       or (
         t.result<>'pass'
         and not (
           t.result='conditional'
           and j.conditional_test_approved_id=t.id
           and j.conditional_test_approved_at is not null
         )
       )
    then raise exception 'latest passing or customer-approved conditional test required'; end if;
  end if;

  if p_status='completed' then
    if not public.is_admin() then
      select sp.company_id into provider_company
      from public.service_providers sp
      where sp.id=r.accepted_provider_id;

      if provider_company is null
      then raise exception 'provider company required'; end if;

      if not public.current_company_has_permission('transaction.confirm')
      then raise exception 'transaction.confirm permission required for completion'; end if;

      select * into q from public.quotes where id=j.quote_id;
      if q.id is null then raise exception 'accepted quote required'; end if;

      if not public.company_user_operation_financial_authorized(
        p_request_id,provider_company,auth.uid(),'transaction_complete',q.estimate_max,'TRY'
      ) then raise exception 'financial authority limit exceeded for transaction completion'; end if;
    end if;

    update public.repair_jobs
    set completed_at=clock_timestamp()
    where id=j.id;

    insert into public.warranties(job_id,starts_on,ends_on,terms)
    select
      j.id,
      current_date,
      (current_date+make_interval(months=>qx.warranty_months))::date,
      'Kabul edilen servis teklifindeki garanti süresi esas alınır.'
    from public.quotes qx
    where qx.id=j.quote_id;

    perform public.refresh_provider_score(r.accepted_provider_id);
  end if;

  update public.repair_requests set status=p_status where id=p_request_id;
end $$;

revoke execute on function
  public.company_financial_authority_enabled(uuid),
  public.capture_transaction_financial_authority_control(),
  public.company_user_financial_authorized(uuid,uuid,text,numeric,text),
  public.company_user_operation_financial_authorized(uuid,uuid,uuid,text,numeric,text),
  public.transaction_financial_context(uuid),
  public.current_user_financial_authority_for_operation(uuid),
  public.financial_authority_candidates_for_operation(uuid,text),
  public.company_financial_authority_snapshot(),
  public.save_company_financial_authority(uuid,text,text,numeric,boolean),
  public.remove_company_financial_authority(uuid,text,text),
  public.set_company_financial_authority_enabled(boolean)
from public,anon;

grant execute on function
  public.current_user_financial_authority_for_operation(uuid),
  public.financial_authority_candidates_for_operation(uuid,text),
  public.company_financial_authority_snapshot(),
  public.save_company_financial_authority(uuid,text,text,numeric,boolean),
  public.remove_company_financial_authority(uuid,text,text),
  public.set_company_financial_authority_enabled(boolean)
to authenticated;

revoke execute on function
  public.company_financial_authority_enabled(uuid),
  public.capture_transaction_financial_authority_control(),
  public.company_user_financial_authorized(uuid,uuid,text,numeric,text),
  public.company_user_operation_financial_authorized(uuid,uuid,uuid,text,numeric,text),
  public.transaction_financial_context(uuid)
from authenticated;

commit;
