begin;

-- WEONDU Temporary Delegation + Four-Eyes / Segregation of Duties

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('company.delegation_manage','Vekâlet ve Dört Göz Yönetimi','Geçici yetki devri ve görev ayrılığı kurallarını yönetebilir.','company',35)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','company.delegation_manage')
on conflict do nothing;

create table if not exists public.company_delegations(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  delegator_user_id uuid not null references public.profiles(id),
  delegate_user_id uuid not null references public.profiles(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text not null,
  status text not null default 'active' check(status in ('active','revoked')),
  created_by uuid not null references public.profiles(id),
  revoked_by uuid references public.profiles(id),
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint company_delegation_people_different check(delegator_user_id<>delegate_user_id),
  constraint company_delegation_period_valid check(ends_at>starts_at),
  constraint company_delegation_period_max check(ends_at<=starts_at+interval '180 days'),
  constraint company_delegation_reason_len check(char_length(trim(reason)) between 5 and 1000),
  foreign key(company_id,delegator_user_id) references public.company_members(company_id,user_id) on delete cascade,
  foreign key(company_id,delegate_user_id) references public.company_members(company_id,user_id) on delete cascade
);

create table if not exists public.company_delegated_permissions(
  delegation_id uuid not null references public.company_delegations(id) on delete cascade,
  permission_code text not null references public.company_permissions(code) on delete cascade,
  primary key(delegation_id,permission_code)
);

create table if not exists public.company_delegated_financial_authorities(
  delegation_id uuid not null references public.company_delegations(id) on delete cascade,
  action_code text not null,
  currency text not null,
  max_amount numeric(18,2),
  is_unlimited boolean not null default false,
  primary key(delegation_id,action_code,currency),
  constraint delegated_financial_action check(action_code in (
    'trade_accept','approval_manager','approval_budget','approval_legal',
    'approval_final','milestone_confirm','transaction_complete'
  )),
  constraint delegated_financial_currency check(currency in ('TRY','USD','EUR','GBP')),
  constraint delegated_financial_limit check(
    (is_unlimited and max_amount is null)
    or (not is_unlimited and max_amount is not null and max_amount>0)
  )
);

create table if not exists public.company_four_eyes_settings(
  company_id uuid primary key references public.companies(id) on delete cascade,
  enabled boolean not null default false,
  trade_accept boolean not null default true,
  internal_approval boolean not null default true,
  milestone_confirm boolean not null default true,
  transaction_complete boolean not null default true,
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now()
);

create index if not exists company_delegations_delegate_active_idx
  on public.company_delegations(company_id,delegate_user_id,status,starts_at,ends_at);
create index if not exists company_delegations_delegator_active_idx
  on public.company_delegations(company_id,delegator_user_id,status,starts_at,ends_at);

alter table public.company_delegations enable row level security;
alter table public.company_delegated_permissions enable row level security;
alter table public.company_delegated_financial_authorities enable row level security;
alter table public.company_four_eyes_settings enable row level security;

create policy company_delegations_read on public.company_delegations
for select to authenticated using(
  public.is_admin()
  or company_id=public.current_company_id()
);

create policy company_delegated_permissions_read on public.company_delegated_permissions
for select to authenticated using(
  public.is_admin()
  or exists(
    select 1 from public.company_delegations d
    where d.id=delegation_id and d.company_id=public.current_company_id()
  )
);

create policy company_delegated_financial_read on public.company_delegated_financial_authorities
for select to authenticated using(
  public.is_admin()
  or exists(
    select 1 from public.company_delegations d
    where d.id=delegation_id and d.company_id=public.current_company_id()
  )
);

create policy company_four_eyes_settings_read on public.company_four_eyes_settings
for select to authenticated using(
  public.is_admin()
  or company_id=public.current_company_id()
);

revoke all on public.company_delegations,public.company_delegated_permissions,
  public.company_delegated_financial_authorities,public.company_four_eyes_settings
from anon,authenticated;
grant select on public.company_delegations,public.company_delegated_permissions,
  public.company_delegated_financial_authorities,public.company_four_eyes_settings
to authenticated;

-- Preserve the non-delegated authority source so delegation can never bootstrap itself.
create or replace function public.company_user_has_permission_direct(
  p_company uuid,p_user uuid,p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select
    public.is_admin()
    or public.company_member_is_base_admin(p_company,p_user)
    or exists(
      select 1
      from public.company_member_function_roles mr
      join public.company_function_role_permissions rp on rp.role_code=mr.role_code
      where mr.company_id=p_company
        and mr.user_id=p_user
        and rp.permission_code=p_permission
    )
$$;

create or replace function public.company_delegation_is_live(p_delegation uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.company_delegations d
    where d.id=p_delegation
      and d.status='active'
      and clock_timestamp()>=d.starts_at
      and clock_timestamp()<d.ends_at
  )
$$;

create or replace function public.company_user_has_permission(
  p_company uuid,p_user uuid,p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select
    public.company_user_has_permission_direct(p_company,p_user,p_permission)
    or exists(
      select 1
      from public.company_delegations d
      join public.company_delegated_permissions dp on dp.delegation_id=d.id
      where d.company_id=p_company
        and d.delegate_user_id=p_user
        and d.status='active'
        and clock_timestamp()>=d.starts_at
        and clock_timestamp()<d.ends_at
        and dp.permission_code=p_permission
        and public.company_user_has_permission_direct(
          p_company,d.delegator_user_id,p_permission
        )
    )
$$;


create or replace function public.company_user_is_live_delegate_for_permission(
  p_company uuid,
  p_delegator uuid,
  p_delegate uuid,
  p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.company_delegations d
    join public.company_delegated_permissions dp on dp.delegation_id=d.id
    where d.company_id=p_company
      and d.delegator_user_id=p_delegator
      and d.delegate_user_id=p_delegate
      and d.status='active'
      and clock_timestamp()>=d.starts_at
      and clock_timestamp()<d.ends_at
      and dp.permission_code=p_permission
      and public.company_user_has_permission_direct(p_company,p_delegator,p_permission)
  )
$$;

create or replace function public.company_user_direct_financial_authorized(
  p_company uuid,p_user uuid,p_action text,p_amount numeric,p_currency text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select
    public.is_admin()
    or (
      exists(
        select 1 from public.company_members cm
        where cm.company_id=p_company and cm.user_id=p_user
      )
      and (
        p_amount is null
        or exists(
          select 1
          from public.company_member_financial_authorities a
          where a.company_id=p_company
            and a.user_id=p_user
            and a.action_code=p_action
            and a.currency=p_currency
            and (a.is_unlimited or (a.max_amount is not null and p_amount<=a.max_amount))
        )
      )
    )
$$;

create or replace function public.company_user_delegated_financial_authorized(
  p_company uuid,p_user uuid,p_action text,p_amount numeric,p_currency text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.company_delegations d
    join public.company_delegated_financial_authorities a on a.delegation_id=d.id
    where d.company_id=p_company
      and d.delegate_user_id=p_user
      and d.status='active'
      and clock_timestamp()>=d.starts_at
      and clock_timestamp()<d.ends_at
      and a.action_code=p_action
      and a.currency=p_currency
      and (
        p_amount is null
        or a.is_unlimited
        or (a.max_amount is not null and p_amount<=a.max_amount)
      )
      and public.company_user_direct_financial_authorized(
        p_company,d.delegator_user_id,p_action,p_amount,p_currency
      )
  )
$$;


create or replace function public.company_user_operation_financial_authorized_from_delegator(
  p_operation uuid,
  p_company uuid,
  p_delegator uuid,
  p_delegate uuid,
  p_action text,
  p_amount numeric,
  p_currency text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare required_control boolean;
begin
  select c.required into required_control
  from public.transaction_financial_authority_controls c
  where c.operation_id=p_operation and c.company_id=p_company;

  required_control:=coalesce(required_control,public.company_financial_authority_enabled(p_company));
  if required_control=false or p_amount is null then return true; end if;
  if p_amount<=0 or p_currency not in ('TRY','USD','EUR','GBP') then return false; end if;

  return exists(
    select 1
    from public.company_delegations d
    join public.company_delegated_financial_authorities a on a.delegation_id=d.id
    where d.company_id=p_company
      and d.delegator_user_id=p_delegator
      and d.delegate_user_id=p_delegate
      and d.status='active'
      and clock_timestamp()>=d.starts_at
      and clock_timestamp()<d.ends_at
      and a.action_code=p_action
      and a.currency=p_currency
      and (a.is_unlimited or (a.max_amount is not null and p_amount<=a.max_amount))
      and public.company_user_direct_financial_authorized(
        p_company,p_delegator,p_action,p_amount,p_currency
      )
  );
end $$;

create or replace function public.company_user_financial_authorized(
  p_company uuid,p_user uuid,p_action text,p_amount numeric,p_currency text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
begin
  if public.is_admin() then return true; end if;
  if p_company is null or p_user is null then return false; end if;
  if not exists(
    select 1 from public.company_members cm
    where cm.company_id=p_company and cm.user_id=p_user
  ) then return false; end if;

  if not public.company_financial_authority_enabled(p_company) then return true; end if;

  if p_amount is null then return true; end if;
  if p_amount<=0 or p_currency not in ('TRY','USD','EUR','GBP') then return false; end if;

  return
    public.company_user_direct_financial_authorized(p_company,p_user,p_action,p_amount,p_currency)
    or public.company_user_delegated_financial_authorized(p_company,p_user,p_action,p_amount,p_currency);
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

  return
    public.company_user_direct_financial_authorized(p_company,p_user,p_action,p_amount,p_currency)
    or public.company_user_delegated_financial_authorized(p_company,p_user,p_action,p_amount,p_currency);
end $$;

create or replace function public.save_company_delegation(p_payload jsonb)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  v uuid;
  delegator uuid;
  delegate uuid;
  starts timestamptz;
  ends timestamptz;
  reason_value text;
  permission_codes text[];
  financial jsonb;
  item jsonb;
  pcode text;
  acode text;
  curr text;
  amount_value numeric;
  unlimited_value boolean;
  delegator_row public.company_member_financial_authorities;
  required_permission text;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission_direct(c,auth.uid(),'company.delegation_manage')
  then raise exception 'not authorized'; end if;

  delegator:=(p_payload->>'delegator_user_id')::uuid;
  delegate:=(p_payload->>'delegate_user_id')::uuid;
  starts:=(p_payload->>'starts_at')::timestamptz;
  ends:=(p_payload->>'ends_at')::timestamptz;
  reason_value:=trim(coalesce(p_payload->>'reason',''));
  permission_codes:=coalesce(array(select jsonb_array_elements_text(coalesce(p_payload->'permissions','[]'::jsonb))),'{}'::text[]);
  financial:=coalesce(p_payload->'financial','[]'::jsonb);

  if delegator=delegate
    or starts is null or ends is null or ends<=starts or ends>starts+interval '180 days'
    or char_length(reason_value) not between 5 and 1000
  then raise exception 'invalid delegation'; end if;

  if not exists(
      select 1 from public.company_members cm join public.profiles p on p.id=cm.user_id
      where cm.company_id=c and cm.user_id=delegator and p.is_active
    )
    or not exists(
      select 1 from public.company_members cm join public.profiles p on p.id=cm.user_id
      where cm.company_id=c and cm.user_id=delegate and p.is_active
    )
  then raise exception 'both delegation parties must be active company members'; end if;

  if delegator<>auth.uid() and not public.company_member_is_base_admin(c,auth.uid())
  then raise exception 'only company admin may create a delegation on behalf of another member'; end if;

  foreach pcode in array permission_codes loop
    if pcode not in (
      'trade.create','trade.respond','trade.accept',
      'transaction.view','transaction.operate','transaction.confirm','transaction.dispute',
      'approval.manager','approval.budget','approval.legal','approval.final',
      'compliance.view','finance.view'
    ) then raise exception 'permission cannot be delegated: %',pcode; end if;

    if not public.company_user_has_permission_direct(c,delegator,pcode)
    then raise exception 'delegator does not directly hold permission: %',pcode; end if;
  end loop;

  insert into public.company_delegations(
    company_id,delegator_user_id,delegate_user_id,starts_at,ends_at,reason,status,created_by
  ) values(c,delegator,delegate,starts,ends,reason_value,'active',auth.uid())
  returning id into v;

  insert into public.company_delegated_permissions(delegation_id,permission_code)
  select v,x from unnest(permission_codes) x
  on conflict do nothing;

  for item in select * from jsonb_array_elements(financial) loop
    acode:=item->>'action_code';
    curr:=item->>'currency';
    unlimited_value:=coalesce((item->>'is_unlimited')::boolean,false);
    amount_value:=case when unlimited_value then null else (item->>'max_amount')::numeric end;

    if acode not in (
      'trade_accept','approval_manager','approval_budget','approval_legal',
      'approval_final','milestone_confirm','transaction_complete'
    ) or curr not in ('TRY','USD','EUR','GBP')
    then raise exception 'invalid delegated financial authority'; end if;

    required_permission:=case acode
      when 'trade_accept' then 'trade.accept'
      when 'approval_manager' then 'approval.manager'
      when 'approval_budget' then 'approval.budget'
      when 'approval_legal' then 'approval.legal'
      when 'approval_final' then 'approval.final'
      when 'milestone_confirm' then 'transaction.confirm'
      when 'transaction_complete' then 'transaction.confirm'
      else null
    end;

    if required_permission is null
       or not public.company_user_has_permission_direct(c,delegator,required_permission)
    then raise exception 'delegator lacks functional permission for financial authority: %',acode; end if;

    insert into public.company_delegated_permissions(delegation_id,permission_code)
    values(v,required_permission)
    on conflict do nothing;

    select * into delegator_row
    from public.company_member_financial_authorities a
    where a.company_id=c and a.user_id=delegator and a.action_code=acode and a.currency=curr;

    if delegator_row.user_id is null
    then raise exception 'delegator has no direct financial authority for % %',acode,curr; end if;

    if unlimited_value and not delegator_row.is_unlimited
    then raise exception 'delegated authority cannot exceed delegator limit'; end if;

    if not unlimited_value and (amount_value is null or amount_value<=0)
    then raise exception 'delegated financial limit must be positive'; end if;

    if not delegator_row.is_unlimited
       and (amount_value is null or amount_value>delegator_row.max_amount)
    then raise exception 'delegated authority cannot exceed delegator limit'; end if;

    insert into public.company_delegated_financial_authorities(
      delegation_id,action_code,currency,max_amount,is_unlimited
    ) values(v,acode,curr,amount_value,unlimited_value);
  end loop;

  if cardinality(permission_codes)=0 and jsonb_array_length(financial)=0
  then raise exception 'delegation must contain at least one authority'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_delegation_created','company_delegation',v,
    jsonb_build_object('company_id',c,'delegator',delegator,'delegate',delegate,'starts_at',starts,'ends_at',ends)
  );

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    delegate,'company_delegation','Geçici vekâlet tanımlandı',
    'Şirketinizde size zaman sınırlı bir WEONDU yetki devri tanımlandı.',
    'company_delegation',v
  );

  return v;
end $$;

create or replace function public.revoke_company_delegation(p_delegation uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  d public.company_delegations;
begin
  c:=public.current_company_id();
  select * into d from public.company_delegations where id=p_delegation and company_id=c for update;
  if c is null or d.id is null or d.status<>'active'
  then raise exception 'active delegation not found'; end if;

  if not (
    public.company_member_is_base_admin(c,auth.uid())
    or d.delegator_user_id=auth.uid()
    or d.delegate_user_id=auth.uid()
    or (d.created_by=auth.uid() and public.company_user_has_permission_direct(c,auth.uid(),'company.delegation_manage'))
  ) then raise exception 'not authorized'; end if;

  update public.company_delegations
  set status='revoked',revoked_by=auth.uid(),revoked_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=p_delegation and company_id=c and status='active';

  if not found then raise exception 'active delegation not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_delegation_revoked','company_delegation',p_delegation,jsonb_build_object('company_id',c));
end $$;

create or replace function public.company_delegation_snapshot()
returns table(
  delegation_id uuid,
  delegator_user_id uuid,
  delegator_name text,
  delegate_user_id uuid,
  delegate_name text,
  starts_at timestamptz,
  ends_at timestamptz,
  reason text,
  status text,
  permission_codes text[],
  financial_authorities jsonb
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;

  return query
  select
    d.id,d.delegator_user_id,p1.full_name,d.delegate_user_id,p2.full_name,
    d.starts_at,d.ends_at,d.reason,d.status,
    coalesce(array(
      select dp.permission_code from public.company_delegated_permissions dp
      where dp.delegation_id=d.id order by dp.permission_code
    ),'{}'::text[]),
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'action_code',a.action_code,'currency',a.currency,
        'max_amount',a.max_amount,'is_unlimited',a.is_unlimited
      ) order by a.action_code,a.currency)
      from public.company_delegated_financial_authorities a
      where a.delegation_id=d.id
    ),'[]'::jsonb)
  from public.company_delegations d
  join public.profiles p1 on p1.id=d.delegator_user_id
  join public.profiles p2 on p2.id=d.delegate_user_id
  where d.company_id=c
  order by
    case when d.status='active' and clock_timestamp()<d.ends_at then 0 else 1 end,
    d.ends_at desc;
end $$;

create or replace function public.set_company_four_eyes_settings(
  p_enabled boolean,
  p_trade_accept boolean,
  p_internal_approval boolean,
  p_milestone_confirm boolean,
  p_transaction_complete boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.company_member_is_base_admin(c,auth.uid())
  then raise exception 'only company admin may change four-eyes settings'; end if;

  if p_enabled and (
    select count(*)
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id
    where cm.company_id=c and p.is_active
  )<2
  then raise exception 'four-eyes rule requires at least two active company members'; end if;

  insert into public.company_four_eyes_settings(
    company_id,enabled,trade_accept,internal_approval,milestone_confirm,transaction_complete,updated_by,updated_at
  ) values(
    c,p_enabled,p_trade_accept,p_internal_approval,p_milestone_confirm,p_transaction_complete,auth.uid(),clock_timestamp()
  )
  on conflict(company_id) do update set
    enabled=excluded.enabled,
    trade_accept=excluded.trade_accept,
    internal_approval=excluded.internal_approval,
    milestone_confirm=excluded.milestone_confirm,
    transaction_complete=excluded.transaction_complete,
    updated_by=auth.uid(),
    updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_four_eyes_settings_changed','company',c,
    jsonb_build_object(
      'enabled',p_enabled,'trade_accept',p_trade_accept,'internal_approval',p_internal_approval,
      'milestone_confirm',p_milestone_confirm,'transaction_complete',p_transaction_complete
    )
  );
end $$;

-- Capture quote/offer maker prospectively. Historical rows remain null and are not guessed.
alter table public.quotes add column if not exists created_by uuid references public.profiles(id);
alter table public.rental_offers add column if not exists created_by uuid references public.profiles(id);

create or replace function public.capture_offer_creator()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if tg_op='INSERT' and new.created_by is null then new.created_by:=auth.uid(); end if;
  if tg_op='UPDATE' and new.created_by is distinct from old.created_by then
    raise exception 'offer creator is immutable';
  end if;
  return new;
end $$;

drop trigger if exists trg_quote_creator on public.quotes;
create trigger trg_quote_creator before insert or update of created_by on public.quotes
for each row execute function public.capture_offer_creator();

drop trigger if exists trg_rental_offer_creator on public.rental_offers;
create trigger trg_rental_offer_creator before insert or update of created_by on public.rental_offers
for each row execute function public.capture_offer_creator();

create or replace function public.transaction_company_initiator(p_operation uuid,p_company uuid)
returns uuid
language plpgsql stable security definer
set search_path=public
as $$
declare
  op public.core_operations;
  result_user uuid;
begin
  select * into op from public.core_operations where id=p_operation;
  if op.id is null then return null; end if;

  if op.company_id=p_company then return op.created_by; end if;

  if op.module_code='market' then
    select r.created_by into result_user
    from public.market_responses r
    where r.post_id=p_operation and r.company_id=p_company and r.status='accepted'
    limit 1;
  elsif op.module_code='service' then
    select q.created_by into result_user
    from public.quotes q
    join public.service_providers sp on sp.id=q.provider_id
    where q.request_id=p_operation and q.status='accepted' and sp.company_id=p_company
    limit 1;
  elsif op.module_code='rental' then
    select o.created_by into result_user
    from public.rental_offers o
    join public.service_providers sp on sp.id=o.provider_id
    where o.request_id=p_operation and o.status='accepted' and sp.company_id=p_company
    limit 1;
  elsif op.module_code='transfer' then
    select o.created_by into result_user
    from public.transfer_offers o
    where o.listing_id=p_operation and o.status='accepted' and o.buyer_company_id=p_company
    limit 1;
  end if;

  return result_user;
end $$;

create or replace function public.company_four_eyes_required(p_company uuid,p_action text)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select coalesce((
    select s.enabled and case p_action
      when 'trade_accept' then s.trade_accept
      when 'internal_approval' then s.internal_approval
      when 'milestone_confirm' then s.milestone_confirm
      when 'transaction_complete' then s.transaction_complete
      else false
    end
    from public.company_four_eyes_settings s where s.company_id=p_company
  ),false)
$$;

create or replace function public.company_four_eyes_allows(
  p_operation uuid,p_company uuid,p_actor uuid,p_action text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare maker uuid;
begin
  if public.is_admin() then return true; end if;
  if not public.company_four_eyes_required(p_company,p_action) then return true; end if;
  maker:=public.transaction_company_initiator(p_operation,p_company);
  if maker is null then return true; end if;
  return maker<>p_actor;
end $$;

create or replace function public.enforce_four_eyes_trade_accept()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  c:=public.current_company_id();

  if tg_table_name='market_posts'
     and old.status::text='active' and new.status::text='matched'
     and new.company_id=c
     and public.company_four_eyes_required(c,'trade_accept')
     and new.created_by=auth.uid()
  then raise exception 'four-eyes rule: operation creator cannot accept the commercial response'; end if;

  if tg_table_name='repair_requests'
     and old.status::text in ('open','quotes_received') and new.status::text='accepted'
     and new.company_id=c
     and public.company_four_eyes_required(c,'trade_accept')
     and new.created_by=auth.uid()
  then raise exception 'four-eyes rule: request creator cannot accept the service quote'; end if;

  if tg_table_name='rental_requests'
     and old.status::text in ('open','offered') and new.status::text='accepted'
     and new.company_id=c
     and public.company_four_eyes_required(c,'trade_accept')
     and new.created_by=auth.uid()
  then raise exception 'four-eyes rule: request creator cannot accept the rental offer'; end if;

  if tg_table_name='transfer_listings'
     and old.status::text='published' and new.status::text='offer_accepted'
     and new.company_id=c
     and public.company_four_eyes_required(c,'trade_accept')
     and new.created_by=auth.uid()
  then raise exception 'four-eyes rule: listing creator cannot accept the transfer offer'; end if;

  return new;
end $$;

drop trigger if exists trg_four_eyes_market_accept on public.market_posts;
create trigger trg_four_eyes_market_accept before update of status on public.market_posts
for each row execute function public.enforce_four_eyes_trade_accept();

drop trigger if exists trg_four_eyes_service_accept on public.repair_requests;
create trigger trg_four_eyes_service_accept before update of status on public.repair_requests
for each row execute function public.enforce_four_eyes_trade_accept();

drop trigger if exists trg_four_eyes_rental_accept on public.rental_requests;
create trigger trg_four_eyes_rental_accept before update of status on public.rental_requests
for each row execute function public.enforce_four_eyes_trade_accept();

drop trigger if exists trg_four_eyes_transfer_accept on public.transfer_listings;
create trigger trg_four_eyes_transfer_accept before update of status on public.transfer_listings
for each row execute function public.enforce_four_eyes_trade_accept();

create or replace function public.enforce_four_eyes_internal_approval()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare
  ch public.transaction_internal_approval_chains;
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  if old.status='pending' and new.status='approved' then
    select * into ch from public.transaction_internal_approval_chains where id=new.chain_id;
    if ch.id is not null
       and public.company_four_eyes_required(ch.company_id,'internal_approval')
       and (
         ch.created_by=auth.uid()
         or not public.company_four_eyes_allows(ch.operation_id,ch.company_id,auth.uid(),'internal_approval')
       )
    then raise exception 'four-eyes rule: preparer or transaction initiator cannot approve the internal control step'; end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_four_eyes_internal_approval on public.transaction_internal_approval_steps;
create trigger trg_four_eyes_internal_approval before update of status on public.transaction_internal_approval_steps
for each row execute function public.enforce_four_eyes_internal_approval();

create or replace function public.enforce_four_eyes_milestone()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  r public.transaction_rooms;
  confirming boolean:=false;
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=new.operation_id;
  if r.operation_id is null or c not in (r.owner_company_id,r.counterparty_company_id) then return new; end if;

  confirming:=
    (c=r.owner_company_id and old.owner_confirmed_at is null and new.owner_confirmed_at is not null)
    or
    (c=r.counterparty_company_id and old.counterparty_confirmed_at is null and new.counterparty_confirmed_at is not null);

  if confirming and not public.company_four_eyes_allows(new.operation_id,c,auth.uid(),'milestone_confirm')
  then raise exception 'four-eyes rule: transaction initiator cannot confirm this milestone'; end if;

  return new;
end $$;

drop trigger if exists trg_four_eyes_milestone on public.transaction_milestones;
create trigger trg_four_eyes_milestone
before update of owner_confirmed_at,counterparty_confirmed_at on public.transaction_milestones
for each row execute function public.enforce_four_eyes_milestone();

create or replace function public.enforce_four_eyes_completion()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  op_id uuid;
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  c:=public.current_company_id();
  if c is null then return new; end if;

  if tg_table_name='market_posts' then
    if old.status<>'completed' and new.status='completed' then op_id:=new.id; else return new; end if;
  elsif tg_table_name='rental_requests' then
    if old.status<>'completed' and new.status='completed' then op_id:=new.id; else return new; end if;
  elsif tg_table_name='transfer_listings' then
    if old.status<>'completed' and new.status='completed' then op_id:=new.id; else return new; end if;
  elsif tg_table_name='repair_requests' then
    if old.status::text<>'completed' and new.status::text='completed' then op_id:=new.id; else return new; end if;
  else
    return new;
  end if;

  if not public.company_four_eyes_allows(op_id,c,auth.uid(),'transaction_complete')
  then raise exception 'four-eyes rule: transaction initiator cannot complete the transaction'; end if;

  return new;
end $$;

drop trigger if exists trg_four_eyes_market_complete on public.market_posts;
create trigger trg_four_eyes_market_complete before update of status on public.market_posts
for each row execute function public.enforce_four_eyes_completion();

drop trigger if exists trg_four_eyes_service_complete on public.repair_requests;
create trigger trg_four_eyes_service_complete before update of status on public.repair_requests
for each row execute function public.enforce_four_eyes_completion();

drop trigger if exists trg_four_eyes_rental_complete on public.rental_requests;
create trigger trg_four_eyes_rental_complete before update of status on public.rental_requests
for each row execute function public.enforce_four_eyes_completion();

drop trigger if exists trg_four_eyes_transfer_complete on public.transfer_listings;
create trigger trg_four_eyes_transfer_complete before update of status on public.transfer_listings
for each row execute function public.enforce_four_eyes_completion();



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
  acting_as_delegate boolean:=false;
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

  if s.approver_user_id<>auth.uid() then
    if required_permission is null
      or not public.company_user_is_live_delegate_for_permission(
        c.company_id,s.approver_user_id,auth.uid(),required_permission
      )
    then raise exception 'not assigned approver or live delegate'; end if;
    acting_as_delegate:=true;
  end if;

  if required_permission is not null
     and not public.company_user_has_permission(c.company_id,auth.uid(),required_permission)
  then raise exception 'approval authority is no longer valid'; end if;

  if p_decision='approve' and authority_action is not null then
    select * into ctx from public.transaction_financial_context(c.operation_id);
    if acting_as_delegate then
      if not public.company_user_operation_financial_authorized_from_delegator(
        c.operation_id,c.company_id,s.approver_user_id,auth.uid(),
        authority_action,ctx.amount,ctx.currency
      ) then raise exception 'delegated financial authority limit exceeded for internal approval'; end if;
    elsif not public.company_user_operation_financial_authorized(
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
      chain_id,operation_id,company_id,step_id,event_type,actor_id,body,metadata
    ) values(
      c.id,c.operation_id,c.company_id,s.id,'step_approved',auth.uid(),
      s.title||case when acting_as_delegate then ' vekâleten onaylandı.' else ' onaylandı.' end,
      jsonb_build_object('assigned_approver',s.approver_user_id,'acted_as_delegate',acting_as_delegate)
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
      chain_id,operation_id,company_id,step_id,event_type,actor_id,body,metadata
    ) values(
      c.id,c.operation_id,c.company_id,s.id,'step_rejected',auth.uid(),
      s.title||' reddedildi: '||trim(p_comment),
      jsonb_build_object('assigned_approver',s.approver_user_id,'acted_as_delegate',acting_as_delegate)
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
      'financial_authority_action',authority_action,'assigned_approver',s.approver_user_id,
      'acted_as_delegate',acting_as_delegate
    )
  );
end $$;

create or replace function public.my_pending_internal_approvals()
returns table(
  chain_id uuid,
  operation_id uuid,
  module_code text,
  chain_title text,
  gate_milestone_code text,
  gate_milestone_title text,
  step_id uuid,
  step_code text,
  step_title text,
  revision integer,
  created_at timestamptz
)
language sql stable security definer
set search_path=public
as $$
  select
    c.id,c.operation_id,r.module_code,c.title,c.gate_milestone_code,m.title,
    s.id,s.step_code,s.title,c.revision,c.created_at
  from public.transaction_internal_approval_chains c
  join public.transaction_rooms r on r.operation_id=c.operation_id
  join public.transaction_milestones m
    on m.operation_id=c.operation_id and m.milestone_code=c.gate_milestone_code
  join public.transaction_internal_approval_steps s on s.chain_id=c.id
  where c.company_id=public.current_company_id()
    and c.status='pending'
    and s.status='pending'
    and (
      s.approver_user_id=auth.uid()
      or public.company_user_is_live_delegate_for_permission(
        c.company_id,s.approver_user_id,auth.uid(),
        case s.step_code
          when 'manager' then 'approval.manager'
          when 'budget_owner' then 'approval.budget'
          when 'legal_compliance' then 'approval.legal'
          when 'final_authority' then 'approval.final'
          else '__none__'
        end
      )
    )
    and not exists(
      select 1 from public.transaction_internal_approval_steps earlier
      where earlier.chain_id=c.id
        and earlier.sort_order<s.sort_order
        and earlier.status<>'approved'
    )
  order by c.updated_at desc,s.sort_order;
$$;

create or replace function public.company_governance_members()
returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text,
  direct_permissions text[],
  direct_financial_authorities jsonb
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission_direct(c,auth.uid(),'company.delegation_manage')
  then raise exception 'not authorized'; end if;

  return query
  select
    cm.user_id,p.full_name,p.job_title,cm.member_role,
    case
      when cm.member_role in ('company_admin','provider_admin')
      then coalesce(array(select cp.code from public.company_permissions cp order by cp.sort_order),'{}'::text[])
      else coalesce(array(
        select distinct rp.permission_code
        from public.company_member_function_roles mr
        join public.company_function_role_permissions rp on rp.role_code=mr.role_code
        where mr.company_id=cm.company_id and mr.user_id=cm.user_id
        order by rp.permission_code
      ),'{}'::text[])
    end,
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'action_code',a.action_code,'currency',a.currency,
        'max_amount',a.max_amount,'is_unlimited',a.is_unlimited
      ) order by a.action_code,a.currency)
      from public.company_member_financial_authorities a
      where a.company_id=cm.company_id and a.user_id=cm.user_id
    ),'[]'::jsonb)
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  where cm.company_id=c and p.is_active
  order by
    case when cm.member_role in ('company_admin','provider_admin') then 0 else 1 end,
    coalesce(p.full_name,'');
end $$;

create or replace function public.company_governance_snapshot()
returns table(
  four_eyes_enabled boolean,
  trade_accept boolean,
  internal_approval boolean,
  milestone_confirm boolean,
  transaction_complete boolean,
  active_delegations bigint
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  return query
  select
    coalesce(s.enabled,false),
    coalesce(s.trade_accept,true),
    coalesce(s.internal_approval,true),
    coalesce(s.milestone_confirm,true),
    coalesce(s.transaction_complete,true),
    (select count(*) from public.company_delegations d
      where d.company_id=c and d.status='active'
        and clock_timestamp()>=d.starts_at and clock_timestamp()<d.ends_at)
  from (select c as company_id) x
  left join public.company_four_eyes_settings s on s.company_id=x.company_id;
end $$;

revoke execute on function
  public.company_user_has_permission_direct(uuid,uuid,text),
  public.company_delegation_is_live(uuid),
  public.company_user_is_live_delegate_for_permission(uuid,uuid,uuid,text),
  public.company_user_direct_financial_authorized(uuid,uuid,text,numeric,text),
  public.company_user_delegated_financial_authorized(uuid,uuid,text,numeric,text),
  public.company_user_operation_financial_authorized_from_delegator(uuid,uuid,uuid,uuid,text,numeric,text),
  public.transaction_company_initiator(uuid,uuid),
  public.company_four_eyes_required(uuid,text),
  public.company_four_eyes_allows(uuid,uuid,uuid,text),
  public.capture_offer_creator(),
  public.enforce_four_eyes_trade_accept(),
  public.enforce_four_eyes_internal_approval(),
  public.enforce_four_eyes_milestone(),
  public.enforce_four_eyes_completion()
from public,anon,authenticated;

revoke execute on function
  public.save_company_delegation(jsonb),
  public.revoke_company_delegation(uuid),
  public.company_delegation_snapshot(),
  public.company_governance_members(),
  public.set_company_four_eyes_settings(boolean,boolean,boolean,boolean,boolean),
  public.company_governance_snapshot()
from public,anon;

grant execute on function
  public.save_company_delegation(jsonb),
  public.revoke_company_delegation(uuid),
  public.company_delegation_snapshot(),
  public.company_governance_members(),
  public.set_company_four_eyes_settings(boolean,boolean,boolean,boolean,boolean),
  public.company_governance_snapshot()
to authenticated;

commit;
