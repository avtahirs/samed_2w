begin;

-- WEONDU Corporate Transaction Policy Engine
-- Company-defined rules become immutable transaction-level obligations once matched.

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('approval.policy_manage','İşlem Politikalarını Yönet','Kurumsal işlem politikalarını oluşturabilir, değiştirebilir ve etkinleştirebilir.','approval',105)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','approval.policy_manage')
on conflict do nothing;

alter table public.transaction_internal_approval_chains
  add column if not exists policy_managed boolean not null default false,
  add column if not exists policy_summary jsonb not null default '{}'::jsonb;

create table if not exists public.company_transaction_policies(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null,
  description text,
  is_active boolean not null default true,
  priority integer not null default 100,
  revision integer not null default 1,
  module_code text not null default 'all',
  gate_mode text not null default 'before_execution',
  amount_min numeric(16,2),
  amount_currency text,
  high_value_only boolean not null default false,
  new_counterparty_only boolean not null default false,
  hs_prefix text,
  country_match text,
  require_manager boolean not null default false,
  require_budget boolean not null default false,
  require_legal boolean not null default false,
  require_final boolean not null default false,
  manager_user_id uuid references public.profiles(id),
  budget_user_id uuid references public.profiles(id),
  legal_user_id uuid references public.profiles(id),
  final_user_id uuid references public.profiles(id),
  required_compliance_checks text[] not null default '{}',
  require_trust_clear boolean not null default false,
  require_shared_document boolean not null default false,
  document_instruction text,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint company_transaction_policy_name check(char_length(name) between 2 and 160),
  constraint company_transaction_policy_description check(description is null or char_length(description)<=2000),
  constraint company_transaction_policy_priority check(priority between 1 and 1000),
  constraint company_transaction_policy_revision check(revision between 1 and 1000000),
  constraint company_transaction_policy_module check(module_code in ('all','market','service','rental','transfer')),
  constraint company_transaction_policy_gate check(gate_mode in ('before_execution','before_completion')),
  constraint company_transaction_policy_amount check(amount_min is null or amount_min>0),
  constraint company_transaction_policy_currency check(amount_currency is null or amount_currency in ('TRY','USD','EUR','GBP')),
  constraint company_transaction_policy_amount_pair check(
    (amount_min is null and amount_currency is null)
    or (amount_min is not null and amount_currency is not null)
  ),
  constraint company_transaction_policy_hs check(hs_prefix is null or hs_prefix ~ '^[0-9]{4,12}$'),
  constraint company_transaction_policy_country check(country_match is null or char_length(country_match) between 2 and 100),
  constraint company_transaction_policy_document check(
    document_instruction is null or char_length(document_instruction) between 3 and 1000
  ),
  constraint company_transaction_policy_manager_user check(not require_manager or manager_user_id is not null),
  constraint company_transaction_policy_budget_user check(not require_budget or budget_user_id is not null),
  constraint company_transaction_policy_legal_user check(not require_legal or legal_user_id is not null),
  constraint company_transaction_policy_final_user check(not require_final or final_user_id is not null),
  constraint company_transaction_policy_has_effect check(
    require_manager or require_budget or require_legal or require_final
    or cardinality(required_compliance_checks)>0
    or require_trust_clear or require_shared_document
  ),
  foreign key(company_id,manager_user_id) references public.company_members(company_id,user_id) on delete restrict,
  foreign key(company_id,budget_user_id) references public.company_members(company_id,user_id) on delete restrict,
  foreign key(company_id,legal_user_id) references public.company_members(company_id,user_id) on delete restrict,
  foreign key(company_id,final_user_id) references public.company_members(company_id,user_id) on delete restrict
);

create index if not exists company_transaction_policies_company_idx
  on public.company_transaction_policies(company_id,is_active,priority desc,updated_at desc);

create table if not exists public.transaction_policy_applications(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  policy_id uuid not null references public.company_transaction_policies(id) on delete restrict,
  policy_revision integer not null,
  policy_priority integer not null,
  policy_name text not null,
  gate_milestone_code text not null,
  require_manager boolean not null,
  require_budget boolean not null,
  require_legal boolean not null,
  require_final boolean not null,
  manager_user_id uuid references public.profiles(id),
  budget_user_id uuid references public.profiles(id),
  legal_user_id uuid references public.profiles(id),
  final_user_id uuid references public.profiles(id),
  required_compliance_checks text[] not null default '{}',
  require_trust_clear boolean not null default false,
  require_shared_document boolean not null default false,
  document_instruction text,
  matched_conditions jsonb not null default '{}'::jsonb,
  applied_at timestamptz not null default now(),
  unique(operation_id,company_id,policy_id),
  foreign key(operation_id,gate_milestone_code)
    references public.transaction_milestones(operation_id,milestone_code) on delete restrict
);

create index if not exists transaction_policy_applications_gate_idx
  on public.transaction_policy_applications(operation_id,company_id,gate_milestone_code,policy_priority desc);

alter table public.company_transaction_policies enable row level security;
alter table public.transaction_policy_applications enable row level security;

drop policy if exists company_transaction_policies_read on public.company_transaction_policies;
create policy company_transaction_policies_read on public.company_transaction_policies
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('approval.policy_manage')
  )
);

drop policy if exists transaction_policy_applications_read on public.transaction_policy_applications;
create policy transaction_policy_applications_read on public.transaction_policy_applications
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.can_access_transaction_room(operation_id)
  )
);

revoke all on public.company_transaction_policies,public.transaction_policy_applications
from anon,authenticated;
grant select on public.company_transaction_policies,public.transaction_policy_applications
to authenticated;

create or replace function public.transaction_policy_context(
  p_operation uuid,
  p_company uuid
) returns table(
  module_code text,
  amount numeric,
  currency text,
  high_value boolean,
  counterparty_company_id uuid,
  new_counterparty boolean,
  hs_code text,
  transaction_country text
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  other_company uuid;
  a numeric;
  cur text;
  hs text;
  country_value text;
  is_new boolean;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or p_company not in (r.owner_company_id,r.counterparty_company_id)
  then raise exception 'transaction policy context unavailable'; end if;

  other_company:=case
    when p_company=r.owner_company_id then r.counterparty_company_id
    else r.owner_company_id
  end;

  if r.module_code='market' then
    select mt.amount,mt.currency,mp.hs_code,coalesce(nullif(mp.origin_country,''),mp.country)
    into a,cur,hs,country_value
    from public.market_accepted_terms mt
    join public.market_posts mp on mp.id=mt.post_id
    where mt.post_id=p_operation;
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

  is_new:=not exists(
    select 1
    from public.transaction_rooms old
    where old.operation_id<>p_operation
      and old.status='completed'
      and (
        (old.owner_company_id=p_company and old.counterparty_company_id=other_company)
        or
        (old.counterparty_company_id=p_company and old.owner_company_id=other_company)
      )
  );

  return query select
    r.module_code,
    a,
    cur,
    case
      when a is null then false
      when cur='TRY' then a>=3000000
      when cur in ('USD','EUR','GBP') then a>=100000
      else false
    end,
    other_company,
    is_new,
    hs,
    country_value;
end $$;

create or replace function public.transaction_policy_gate_milestone(
  p_operation uuid,
  p_gate_mode text
) returns text
language sql stable security definer
set search_path=public
as $$
  select case
    when p_gate_mode='before_completion' then (
      select m.milestone_code
      from public.transaction_milestones m
      where m.operation_id=p_operation
        and m.milestone_code='completion_ready'
      limit 1
    )
    else (
      select m.milestone_code
      from public.transaction_milestones m
      where m.operation_id=p_operation
        and m.milestone_code<>'offer_accepted'
        and m.is_required
        and m.completed_at is null
      order by m.sort_order
      limit 1
    )
  end
$$;

create or replace function public.company_transaction_policy_matches(
  p_policy uuid,
  p_operation uuid,
  p_company uuid
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare
  p public.company_transaction_policies;
  ctx record;
begin
  select * into p from public.company_transaction_policies where id=p_policy;
  if p.id is null or not p.is_active or p.company_id<>p_company then return false; end if;

  select * into ctx from public.transaction_policy_context(p_operation,p_company);

  if p.module_code<>'all' and p.module_code<>ctx.module_code then return false; end if;

  if p.amount_min is not null then
    if ctx.amount is null or ctx.currency<>p.amount_currency or ctx.amount<p.amount_min
    then return false; end if;
  end if;

  if p.high_value_only and not ctx.high_value then return false; end if;
  if p.new_counterparty_only and not ctx.new_counterparty then return false; end if;

  if p.hs_prefix is not null then
    if ctx.hs_code is null or left(ctx.hs_code,char_length(p.hs_prefix))<>p.hs_prefix
    then return false; end if;
  end if;

  if p.country_match is not null then
    if ctx.transaction_country is null
       or lower(trim(ctx.transaction_country))<>lower(trim(p.country_match))
    then return false; end if;
  end if;

  return true;
end $$;

create or replace function public.transaction_policy_sync_approval_chain(
  p_operation uuid,
  p_company uuid,
  p_gate text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_chain_id uuid;
  chain_status text;
  creator uuid;
  manager_required boolean;
  budget_required boolean;
  legal_required boolean;
  final_required boolean;
  manager_user uuid;
  budget_user uuid;
  legal_user uuid;
  final_user uuid;
  missing_steps integer:=0;
  pending_steps integer:=0;
  first_pending uuid;
  created_now boolean:=false;
begin
  select
    coalesce(bool_or(a.require_manager),false),
    coalesce(bool_or(a.require_budget),false),
    coalesce(bool_or(a.require_legal),false),
    coalesce(bool_or(a.require_final),false)
  into manager_required,budget_required,legal_required,final_required
  from public.transaction_policy_applications a
  where a.operation_id=p_operation
    and a.company_id=p_company
    and a.gate_milestone_code=p_gate;

  if not (manager_required or budget_required or legal_required or final_required) then
    return null;
  end if;

  select p.created_by into creator
  from public.transaction_policy_applications a
  join public.company_transaction_policies p on p.id=a.policy_id
  where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_gate
  order by a.policy_priority desc,a.applied_at asc
  limit 1;

  if manager_required then
    select a.manager_user_id into manager_user
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_gate
      and a.require_manager
    order by a.policy_priority desc,a.applied_at desc limit 1;
  end if;
  if budget_required then
    select a.budget_user_id into budget_user
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_gate
      and a.require_budget
    order by a.policy_priority desc,a.applied_at desc limit 1;
  end if;
  if legal_required then
    select a.legal_user_id into legal_user
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_gate
      and a.require_legal
    order by a.policy_priority desc,a.applied_at desc limit 1;
  end if;
  if final_required then
    select a.final_user_id into final_user
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_gate
      and a.require_final
    order by a.policy_priority desc,a.applied_at desc limit 1;
  end if;

  select c.id,c.status into v_chain_id,chain_status
  from public.transaction_internal_approval_chains c
  where c.operation_id=p_operation
    and c.company_id=p_company
    and c.gate_milestone_code=p_gate
  for update;

  if v_chain_id is null then
    insert into public.transaction_internal_approval_chains(
      operation_id,company_id,gate_milestone_code,title,note,status,created_by,policy_managed,policy_summary
    ) values(
      p_operation,p_company,p_gate,
      'Kurumsal Politika Onayı',
      'WEONDU şirket işlem politikaları tarafından otomatik oluşturuldu.',
      'pending',creator,true,
      jsonb_build_object('automatic',true,'gate',p_gate)
    ) returning id into v_chain_id;
    chain_status:='pending';
    created_now:=true;

    insert into public.transaction_internal_approval_steps(
      chain_id,step_code,title,sort_order,approver_user_id,status,decision_comment,decided_at
    ) values(
      v_chain_id,'prepared_by','Politika Motoru / Hazırlık',10,creator,
      'approved','Kurumsal işlem politikası otomatik uygulandı.',clock_timestamp()
    );
  else
    update public.transaction_internal_approval_chains
    set policy_managed=true,
        policy_summary=coalesce(policy_summary,'{}'::jsonb)||jsonb_build_object('automatic',true,'gate',p_gate),
        updated_at=clock_timestamp()
    where id=v_chain_id;
  end if;

  if manager_required
     and manager_user is not null
     and public.company_user_has_permission(p_company,manager_user,'approval.manager')
  then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v_chain_id,'manager','Yönetici Onayı',20,manager_user)
    on conflict(chain_id,step_code) do update set
      approver_user_id=case
        when public.transaction_internal_approval_steps.status='approved'
        then public.transaction_internal_approval_steps.approver_user_id
        else excluded.approver_user_id
      end,
      updated_at=clock_timestamp();
  end if;

  if budget_required
     and budget_user is not null
     and public.company_user_has_permission(p_company,budget_user,'approval.budget')
  then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v_chain_id,'budget_owner','Bütçe Sahibi Onayı',30,budget_user)
    on conflict(chain_id,step_code) do update set
      approver_user_id=case
        when public.transaction_internal_approval_steps.status='approved'
        then public.transaction_internal_approval_steps.approver_user_id
        else excluded.approver_user_id
      end,
      updated_at=clock_timestamp();
  end if;

  if legal_required
     and legal_user is not null
     and public.company_user_has_permission(p_company,legal_user,'approval.legal')
  then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v_chain_id,'legal_compliance','Hukuk / Uyum Onayı',40,legal_user)
    on conflict(chain_id,step_code) do update set
      approver_user_id=case
        when public.transaction_internal_approval_steps.status='approved'
        then public.transaction_internal_approval_steps.approver_user_id
        else excluded.approver_user_id
      end,
      updated_at=clock_timestamp();
  end if;

  if final_required
     and final_user is not null
     and public.company_user_has_permission(p_company,final_user,'approval.final')
  then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v_chain_id,'final_authority','Nihai Şirket Onayı',50,final_user)
    on conflict(chain_id,step_code) do update set
      approver_user_id=case
        when public.transaction_internal_approval_steps.status='approved'
        then public.transaction_internal_approval_steps.approver_user_id
        else excluded.approver_user_id
      end,
      updated_at=clock_timestamp();
  end if;

  missing_steps:=
    (case when manager_required and not exists(
      select 1 from public.transaction_internal_approval_steps s where s.chain_id=v_chain_id and s.step_code='manager'
    ) then 1 else 0 end)
    +(case when budget_required and not exists(
      select 1 from public.transaction_internal_approval_steps s where s.chain_id=v_chain_id and s.step_code='budget_owner'
    ) then 1 else 0 end)
    +(case when legal_required and not exists(
      select 1 from public.transaction_internal_approval_steps s where s.chain_id=v_chain_id and s.step_code='legal_compliance'
    ) then 1 else 0 end)
    +(case when final_required and not exists(
      select 1 from public.transaction_internal_approval_steps s where s.chain_id=v_chain_id and s.step_code='final_authority'
    ) then 1 else 0 end);

  select count(*)::integer into pending_steps
  from public.transaction_internal_approval_steps
  where chain_id=v_chain_id and status='pending';

  if chain_status<>'rejected' then
    if missing_steps=0 and pending_steps=0 then
      update public.transaction_internal_approval_chains
      set status='approved',completed_at=coalesce(completed_at,clock_timestamp()),updated_at=clock_timestamp()
      where id=v_chain_id;
    else
      update public.transaction_internal_approval_chains
      set status='pending',completed_at=null,updated_at=clock_timestamp()
      where id=v_chain_id;
    end if;
  end if;

  if created_now then
    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,event_type,actor_id,body,metadata
    ) values(
      v_chain_id,p_operation,p_company,'chain_created',creator,
      'Kurumsal işlem politikaları için otomatik onay zinciri oluşturuldu.',
      jsonb_build_object('policy_managed',true,'gate',p_gate)
    );
  end if;

  if created_now or chain_status='approved' then
    select s.approver_user_id into first_pending
    from public.transaction_internal_approval_steps s
    where s.chain_id=v_chain_id and s.status='pending'
    order by s.sort_order limit 1;

    if first_pending is not null then
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      values(
        first_pending,'internal_approval_required','Kurumsal politika onayı bekleniyor',
        'Şirket işlem politikanız bu işlem için kurum içi onay gerektiriyor.',
        'transaction_room',p_operation
      );
    end if;
  end if;

  return v_chain_id;
end $$;

create or replace function public.apply_company_transaction_policies(
  p_operation uuid,
  p_company uuid
) returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  p public.company_transaction_policies;
  ctx record;
  gate_code text;
  applied_count integer:=0;
  chain_gate text;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or r.status<>'open'
     or p_company not in (r.owner_company_id,r.counterparty_company_id)
  then return 0; end if;

  select * into ctx from public.transaction_policy_context(p_operation,p_company);

  for p in
    select *
    from public.company_transaction_policies
    where company_id=p_company and is_active
    order by priority desc,created_at asc
  loop
    if public.company_transaction_policy_matches(p.id,p_operation,p_company) then
      gate_code:=public.transaction_policy_gate_milestone(p_operation,p.gate_mode);
      if gate_code is not null then
        insert into public.transaction_policy_applications(
          operation_id,company_id,policy_id,policy_revision,policy_priority,policy_name,
          gate_milestone_code,
          require_manager,require_budget,require_legal,require_final,
          manager_user_id,budget_user_id,legal_user_id,final_user_id,
          required_compliance_checks,require_trust_clear,require_shared_document,document_instruction,
          matched_conditions
        ) values(
          p_operation,p_company,p.id,p.revision,p.priority,p.name,
          gate_code,
          p.require_manager,p.require_budget,p.require_legal,p.require_final,
          p.manager_user_id,p.budget_user_id,p.legal_user_id,p.final_user_id,
          p.required_compliance_checks,p.require_trust_clear,p.require_shared_document,p.document_instruction,
          jsonb_build_object(
            'module',ctx.module_code,
            'amount',ctx.amount,
            'currency',ctx.currency,
            'high_value',ctx.high_value,
            'new_counterparty',ctx.new_counterparty,
            'hs_code',ctx.hs_code,
            'transaction_country',ctx.transaction_country,
            'counterparty_company_id',ctx.counterparty_company_id
          )
        )
        on conflict(operation_id,company_id,policy_id) do nothing;

        if found then applied_count:=applied_count+1; end if;
      end if;
    end if;
  end loop;

  for chain_gate in
    select distinct a.gate_milestone_code
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company
  loop
    perform public.transaction_policy_sync_approval_chain(p_operation,p_company,chain_gate);
  end loop;

  if applied_count>0 then
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(
      auth.uid(),'transaction_policies_applied','transaction_room',p_operation,
      jsonb_build_object('company_id',p_company,'new_applications',applied_count)
    );
  end if;

  return applied_count;
end $$;

create or replace function public.apply_transaction_policies_after_milestones()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare r public.transaction_rooms;
begin
  if new.milestone_code<>'completion_ready' then return new; end if;

  select * into r from public.transaction_rooms where operation_id=new.operation_id;
  if r.operation_id is not null and r.status='open' then
    perform public.apply_company_transaction_policies(new.operation_id,r.owner_company_id);
    perform public.apply_company_transaction_policies(new.operation_id,r.counterparty_company_id);
  end if;
  return new;
end $$;

drop trigger if exists trg_apply_transaction_policies_after_milestones on public.transaction_milestones;
create trigger trg_apply_transaction_policies_after_milestones
after insert on public.transaction_milestones
for each row execute function public.apply_transaction_policies_after_milestones();

create or replace function public.transaction_policy_gate_snapshot(
  p_operation uuid,
  p_company uuid,
  p_milestone text
) returns table(
  ready boolean,
  policy_count integer,
  approval_ready boolean,
  compliance_ready boolean,
  trust_ready boolean,
  document_ready boolean,
  blockers jsonb
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  other_company uuid;
  policies integer;
  approvals_ok boolean:=true;
  compliance_ok boolean:=true;
  trust_ok boolean:=true;
  document_ok boolean:=true;
  block_list jsonb:='[]'::jsonb;
  req text;
  st text;
  trust record;
  chain uuid;
begin
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null
     or p_company not in (r.owner_company_id,r.counterparty_company_id)
     or (not public.is_admin() and p_company<>public.current_company_id())
  then raise exception 'transaction policy gate unavailable'; end if;

  other_company:=case
    when p_company=r.owner_company_id then r.counterparty_company_id
    else r.owner_company_id
  end;

  select count(*)::integer into policies
  from public.transaction_policy_applications a
  where a.operation_id=p_operation
    and a.company_id=p_company
    and a.gate_milestone_code=p_milestone;

  if policies=0 then
    return query select true,0,true,true,true,true,'[]'::jsonb;
    return;
  end if;

  select c.id into chain
  from public.transaction_internal_approval_chains c
  where c.operation_id=p_operation
    and c.company_id=p_company
    and c.gate_milestone_code=p_milestone
  limit 1;

  if exists(
    select 1
    from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_milestone
      and a.require_manager
  ) and not exists(
    select 1 from public.transaction_internal_approval_steps s
    where s.chain_id=chain and s.step_code='manager' and s.status='approved'
  ) then
    approvals_ok:=false;
    block_list:=block_list||jsonb_build_array(jsonb_build_object(
      'code','approval_manager','label','Yönetici onayı tamamlanmadı'
    ));
  end if;

  if exists(
    select 1 from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_milestone
      and a.require_budget
  ) and not exists(
    select 1 from public.transaction_internal_approval_steps s
    where s.chain_id=chain and s.step_code='budget_owner' and s.status='approved'
  ) then
    approvals_ok:=false;
    block_list:=block_list||jsonb_build_array(jsonb_build_object(
      'code','approval_budget','label','Bütçe sahibi onayı tamamlanmadı'
    ));
  end if;

  if exists(
    select 1 from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_milestone
      and a.require_legal
  ) and not exists(
    select 1 from public.transaction_internal_approval_steps s
    where s.chain_id=chain and s.step_code='legal_compliance' and s.status='approved'
  ) then
    approvals_ok:=false;
    block_list:=block_list||jsonb_build_array(jsonb_build_object(
      'code','approval_legal','label','Hukuk / uyum onayı tamamlanmadı'
    ));
  end if;

  if exists(
    select 1 from public.transaction_policy_applications a
    where a.operation_id=p_operation and a.company_id=p_company and a.gate_milestone_code=p_milestone
      and a.require_final
  ) and not exists(
    select 1 from public.transaction_internal_approval_steps s
    where s.chain_id=chain and s.step_code='final_authority' and s.status='approved'
  ) then
    approvals_ok:=false;
    block_list:=block_list||jsonb_build_array(jsonb_build_object(
      'code','approval_final','label','Nihai şirket onayı tamamlanmadı'
    ));
  end if;

  for req in
    select distinct x
    from public.transaction_policy_applications a,
         unnest(a.required_compliance_checks) x
    where a.operation_id=p_operation
      and a.company_id=p_company
      and a.gate_milestone_code=p_milestone
  loop
    st:=public.company_compliance_status(other_company,req);
    if st<>'clear' then
      compliance_ok:=false;
      block_list:=block_list||jsonb_build_array(jsonb_build_object(
        'code','compliance_'||req,
        'label','Karşı taraf için zorunlu uyum kontrolü hazır değil: '||replace(req,'_',' '),
        'status',st
      ));
    end if;
  end loop;

  if exists(
    select 1
    from public.transaction_policy_applications a
    where a.operation_id=p_operation
      and a.company_id=p_company
      and a.gate_milestone_code=p_milestone
      and a.require_trust_clear
  ) then
    select * into trust from public.transaction_trust_snapshot(p_operation);
    if trust.gate_status<>'clear' then
      trust_ok:=false;
      block_list:=block_list||jsonb_build_array(jsonb_build_object(
        'code','trust_clear',
        'label','Şirket politikası bu aşama için tamamen açık güven kapısı gerektiriyor',
        'status',trust.gate_status
      ));
    end if;
  end if;

  if exists(
    select 1
    from public.transaction_policy_applications a
    where a.operation_id=p_operation
      and a.company_id=p_company
      and a.gate_milestone_code=p_milestone
      and a.require_shared_document
  ) and not exists(
    select 1
    from public.transaction_room_documents d
    where d.operation_id=p_operation
      and d.milestone_code=p_milestone
      and d.company_id=p_company
      and d.layer='shared'
  ) then
    document_ok:=false;
    block_list:=block_list||jsonb_build_array(jsonb_build_object(
      'code','policy_document',
      'label','Şirket politikasının istediği ortak kanıt belgesi eklenmedi'
    ));
  end if;

  return query select
    approvals_ok and compliance_ok and trust_ok and document_ok,
    policies,
    approvals_ok,
    compliance_ok,
    trust_ok,
    document_ok,
    block_list;
end $$;

create or replace function public.transaction_policy_gate_ready(
  p_operation uuid,
  p_company uuid,
  p_milestone text
) returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare s record;
begin
  select * into s from public.transaction_policy_gate_snapshot(p_operation,p_company,p_milestone);
  return coalesce(s.ready,true);
end $$;

create or replace function public.my_transaction_policy_applications(p_operation uuid)
returns table(
  application_id uuid,
  policy_id uuid,
  policy_name text,
  policy_revision integer,
  policy_priority integer,
  gate_milestone_code text,
  require_manager boolean,
  require_budget boolean,
  require_legal boolean,
  require_final boolean,
  required_compliance_checks text[],
  require_trust_clear boolean,
  require_shared_document boolean,
  document_instruction text,
  matched_conditions jsonb,
  applied_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  return query
  select
    a.id,a.policy_id,a.policy_name,a.policy_revision,a.policy_priority,a.gate_milestone_code,
    a.require_manager,a.require_budget,a.require_legal,a.require_final,
    a.required_compliance_checks,a.require_trust_clear,a.require_shared_document,
    a.document_instruction,a.matched_conditions,a.applied_at
  from public.transaction_policy_applications a
  where a.operation_id=p_operation and a.company_id=c
  order by a.policy_priority desc,a.applied_at asc;
end $$;

create or replace function public.save_company_transaction_policy(p_payload jsonb)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  v uuid;
  existing public.company_transaction_policies;
  policy_name text;
  policy_description text;
  module_value text;
  gate_value text;
  priority_value integer;
  amount_value numeric;
  currency_value text;
  high_value_value boolean;
  new_counterparty_value boolean;
  hs_value text;
  country_value text;
  manager_required boolean;
  budget_required boolean;
  legal_required boolean;
  final_required boolean;
  manager_user uuid;
  budget_user uuid;
  legal_user uuid;
  final_user uuid;
  checks text[];
  trust_clear_value boolean;
  document_required_value boolean;
  document_note text;
  active_value boolean;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('approval.policy_manage')
  then raise exception 'not authorized'; end if;

  v:=nullif(p_payload->>'id','')::uuid;
  policy_name:=trim(coalesce(p_payload->>'name',''));
  policy_description:=nullif(trim(coalesce(p_payload->>'description','')),'');
  module_value:=coalesce(nullif(p_payload->>'module_code',''),'all');
  gate_value:=coalesce(nullif(p_payload->>'gate_mode',''),'before_execution');
  priority_value:=coalesce(nullif(p_payload->>'priority','')::integer,100);
  amount_value:=nullif(p_payload->>'amount_min','')::numeric;
  currency_value:=nullif(p_payload->>'amount_currency','');
  high_value_value:=coalesce((p_payload->>'high_value_only')::boolean,false);
  new_counterparty_value:=coalesce((p_payload->>'new_counterparty_only')::boolean,false);
  hs_value:=public.normalize_hs_code(p_payload->>'hs_prefix');
  country_value:=nullif(trim(coalesce(p_payload->>'country_match','')),'');
  manager_required:=coalesce((p_payload->>'require_manager')::boolean,false);
  budget_required:=coalesce((p_payload->>'require_budget')::boolean,false);
  legal_required:=coalesce((p_payload->>'require_legal')::boolean,false);
  final_required:=coalesce((p_payload->>'require_final')::boolean,false);
  manager_user:=nullif(p_payload->>'manager_user_id','')::uuid;
  budget_user:=nullif(p_payload->>'budget_user_id','')::uuid;
  legal_user:=nullif(p_payload->>'legal_user_id','')::uuid;
  final_user:=nullif(p_payload->>'final_user_id','')::uuid;
  checks:=coalesce(array(
    select distinct value
    from jsonb_array_elements_text(coalesce(p_payload->'required_compliance_checks','[]'::jsonb))
    order by value
  ),'{}'::text[]);
  trust_clear_value:=coalesce((p_payload->>'require_trust_clear')::boolean,false);
  document_required_value:=coalesce((p_payload->>'require_shared_document')::boolean,false);
  document_note:=nullif(trim(coalesce(p_payload->>'document_instruction','')),'');
  active_value:=coalesce((p_payload->>'is_active')::boolean,true);

  if char_length(policy_name) not between 2 and 160
    or char_length(coalesce(policy_description,''))>2000
    or module_value not in ('all','market','service','rental','transfer')
    or gate_value not in ('before_execution','before_completion')
    or priority_value not between 1 and 1000
    or (amount_value is not null and amount_value<=0)
    or ((amount_value is null)<>(currency_value is null))
    or (currency_value is not null and currency_value not in ('TRY','USD','EUR','GBP'))
    or (hs_value is not null and char_length(hs_value) not between 4 and 12)
    or char_length(coalesce(country_value,''))>100
    or char_length(coalesce(document_note,''))>1000
    or exists(
      select 1 from unnest(checks) x
      where x not in (
        'kyb_registration','sanctions_screening','beneficial_owner','signatory_authority',
        'tax_registry','adverse_media','bank_account'
      )
    )
  then raise exception 'invalid transaction policy'; end if;

  if not (
    manager_required or budget_required or legal_required or final_required
    or cardinality(checks)>0 or trust_clear_value or document_required_value
  ) then raise exception 'transaction policy must impose at least one control'; end if;

  if manager_required then
    perform public.assert_internal_approval_member(c,manager_user,'approval.manager');
  else manager_user:=null;
  end if;
  if budget_required then
    perform public.assert_internal_approval_member(c,budget_user,'approval.budget');
  else budget_user:=null;
  end if;
  if legal_required then
    perform public.assert_internal_approval_member(c,legal_user,'approval.legal');
  else legal_user:=null;
  end if;
  if final_required then
    perform public.assert_internal_approval_member(c,final_user,'approval.final');
  else final_user:=null;
  end if;

  if document_required_value and document_note is null then
    document_note:='Bu politika için ilgili aşamaya şirketiniz tarafından ortak kanıt belgesi eklenmelidir.';
  end if;
  if not document_required_value then document_note:=null; end if;

  if v is null then
    insert into public.company_transaction_policies(
      company_id,name,description,is_active,priority,module_code,gate_mode,
      amount_min,amount_currency,high_value_only,new_counterparty_only,hs_prefix,country_match,
      require_manager,require_budget,require_legal,require_final,
      manager_user_id,budget_user_id,legal_user_id,final_user_id,
      required_compliance_checks,require_trust_clear,require_shared_document,document_instruction,
      created_by
    ) values(
      c,policy_name,policy_description,active_value,priority_value,module_value,gate_value,
      amount_value,currency_value,high_value_value,new_counterparty_value,hs_value,country_value,
      manager_required,budget_required,legal_required,final_required,
      manager_user,budget_user,legal_user,final_user,
      checks,trust_clear_value,document_required_value,document_note,
      auth.uid()
    ) returning id into v;
  else
    select * into existing from public.company_transaction_policies where id=v for update;
    if existing.id is null or existing.company_id<>c then raise exception 'policy not found'; end if;

    update public.company_transaction_policies set
      name=policy_name,
      description=policy_description,
      is_active=active_value,
      priority=priority_value,
      revision=revision+1,
      module_code=module_value,
      gate_mode=gate_value,
      amount_min=amount_value,
      amount_currency=currency_value,
      high_value_only=high_value_value,
      new_counterparty_only=new_counterparty_value,
      hs_prefix=hs_value,
      country_match=country_value,
      require_manager=manager_required,
      require_budget=budget_required,
      require_legal=legal_required,
      require_final=final_required,
      manager_user_id=manager_user,
      budget_user_id=budget_user,
      legal_user_id=legal_user,
      final_user_id=final_user,
      required_compliance_checks=checks,
      require_trust_clear=trust_clear_value,
      require_shared_document=document_required_value,
      document_instruction=document_note,
      updated_at=clock_timestamp()
    where id=v;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_transaction_policy_saved','company_transaction_policy',v,
    jsonb_build_object('company_id',c,'active',active_value,'module',module_value,'gate',gate_value)
  );

  return v;
end $$;

create or replace function public.set_company_transaction_policy_active(
  p_policy uuid,
  p_active boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('approval.policy_manage')
  then raise exception 'not authorized'; end if;

  update public.company_transaction_policies
  set is_active=p_active,revision=revision+1,updated_at=clock_timestamp()
  where id=p_policy and company_id=c;
  if not found then raise exception 'policy not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_transaction_policy_status_changed','company_transaction_policy',p_policy,
    jsonb_build_object('company_id',c,'active',p_active)
  );
end $$;

create or replace function public.sync_my_transaction_policies(p_operation uuid)
returns integer
language plpgsql security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null
     or not public.current_company_has_permission('approval.policy_manage')
     or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;
  return public.apply_company_transaction_policies(p_operation,c);
end $$;


create or replace function public.assert_policy_assignee_change_allowed(
  p_company uuid,
  p_user uuid
) returns void
language plpgsql stable security definer
set search_path=public
as $$
begin
  if exists(
    select 1
    from public.company_transaction_policies p
    where p.company_id=p_company
      and p.is_active
      and (
        (p.require_manager and p.manager_user_id=p_user)
        or (p.require_budget and p.budget_user_id=p_user)
        or (p.require_legal and p.legal_user_id=p_user)
        or (p.require_final and p.final_user_id=p_user)
      )
  ) then
    raise exception 'member is assigned to an active transaction policy; reassign the policy first';
  end if;
end $$;

create or replace function public.set_company_member_function_roles(
  p_user uuid,p_roles text[]
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  roles text[];
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;
  if p_user=auth.uid() and public.company_member_is_base_admin(c,p_user)
  then raise exception 'base administrator roles are implicit and cannot be replaced'; end if;
  if not exists(select 1 from public.company_members where company_id=c and user_id=p_user)
  then raise exception 'company member not found'; end if;

  perform public.assert_policy_assignee_change_allowed(c,p_user);

  roles:=coalesce(array(
    select distinct trim(x)
    from unnest(coalesce(p_roles,'{}'::text[])) x
    where trim(x)<>''
  ),'{}'::text[]);

  if exists(
    select 1 from unnest(roles) x
    where not exists(select 1 from public.company_function_roles fr where fr.code=x)
  ) then raise exception 'invalid functional role'; end if;

  delete from public.company_member_function_roles
  where company_id=c and user_id=p_user;

  insert into public.company_member_function_roles(company_id,user_id,role_code,assigned_by)
  select c,p_user,x,auth.uid()
  from unnest(roles) x;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_roles_updated','company',c,
    jsonb_build_object('user_id',p_user,'roles',roles)
  );

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select p_user,'company_roles_updated','Şirket yetkileriniz güncellendi',
    case when cardinality(roles)=0
      then 'Fonksiyonel şirket rolleriniz kaldırıldı.'
      else 'Fonksiyonel şirket rolleriniz güncellendi: '||array_to_string(roles,', ')
    end,
    'company',c
  where p_user<>auth.uid();
end $$;

create or replace function public.set_company_member_admin(p_user uuid,p_make_admin boolean)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  my_role text;
  target_role text;
  provider_company boolean;
  admin_count integer;
begin
  c:=public.current_company_id();
  select member_role into my_role from public.company_members where company_id=c and user_id=auth.uid();
  if c is null or my_role not in ('company_admin','provider_admin') then raise exception 'not authorized'; end if;
  if p_user=auth.uid() and not p_make_admin then raise exception 'cannot demote yourself'; end if;

  select member_role into target_role from public.company_members
  where company_id=c and user_id=p_user for update;
  if target_role is null then raise exception 'company member not found'; end if;

  if not p_make_admin then
    perform public.assert_policy_assignee_change_allowed(c,p_user);
  end if;

  provider_company:=exists(select 1 from public.service_providers where company_id=c);

  if p_make_admin then
    update public.company_members
    set member_role=case when provider_company then 'provider_admin' else 'company_admin' end
    where company_id=c and user_id=p_user;
  else
    if target_role in ('company_admin','provider_admin') then
      select count(*)::integer into admin_count from public.company_members
      where company_id=c and member_role in ('company_admin','provider_admin');
      if admin_count<=1 then raise exception 'company must retain an administrator'; end if;
    end if;
    update public.company_members set member_role='member'
    where company_id=c and user_id=p_user;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_admin_changed','company',c,
    jsonb_build_object('user_id',p_user,'is_admin',p_make_admin)
  );
end $$;

-- Approval authority is re-checked at decision time so stale role assignments cannot be used.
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

  if required_permission is not null
     and not public.company_user_has_permission(c.company_id,auth.uid(),required_permission)
  then raise exception 'approval authority is no longer valid'; end if;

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
      c.id,c.operation_id,c.company_id,s.id,'step_approved',auth.uid(),
      s.title||' onaylandı.'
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
      c.id,c.operation_id,c.company_id,s.id,'step_rejected',auth.uid(),
      s.title||' reddedildi: '||trim(p_comment)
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
    jsonb_build_object('step_id',s.id,'step_code',s.step_code,'decision',p_decision,'revision',c.revision)
  );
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
    or not public.current_company_has_permission('transaction.confirm')
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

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

create or replace function public.remove_company_member(p_user uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  target_role text;
  admin_count integer;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;
  if p_user=auth.uid() then raise exception 'cannot remove yourself'; end if;

  select member_role into target_role
  from public.company_members
  where company_id=c and user_id=p_user for update;
  if target_role is null then raise exception 'company member not found'; end if;

  if exists(
    select 1
    from public.transaction_internal_approval_steps s
    join public.transaction_internal_approval_chains ch on ch.id=s.chain_id
    where ch.company_id=c
      and ch.status='pending'
      and s.status='pending'
      and s.approver_user_id=p_user
  ) then raise exception 'member has pending transaction approvals'; end if;

  if exists(
    select 1
    from public.company_transaction_policies p
    where p.company_id=c
      and p.is_active
      and p_user in (p.manager_user_id,p.budget_user_id,p.legal_user_id,p.final_user_id)
  ) then raise exception 'member is assigned to an active transaction policy'; end if;

  if target_role in ('company_admin','provider_admin') then
    select count(*)::integer into admin_count
    from public.company_members
    where company_id=c and member_role in ('company_admin','provider_admin');
    if admin_count<=1 then raise exception 'company must retain an administrator'; end if;
  end if;

  delete from public.company_members where company_id=c and user_id=p_user;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_removed','company',c,jsonb_build_object('user_id',p_user));

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    p_user,'company_member_removed','Şirket üyeliğiniz sonlandırıldı',
    'WEONDU şirket üyeliğiniz bir şirket yöneticisi tarafından sonlandırıldı.',
    'company',c
  );
end $$;

revoke execute on function
  public.assert_policy_assignee_change_allowed(uuid,uuid),
  public.transaction_policy_context(uuid,uuid),
  public.transaction_policy_gate_milestone(uuid,text),
  public.company_transaction_policy_matches(uuid,uuid,uuid),
  public.transaction_policy_sync_approval_chain(uuid,uuid,text),
  public.apply_company_transaction_policies(uuid,uuid),
  public.apply_transaction_policies_after_milestones(),
  public.transaction_policy_gate_snapshot(uuid,uuid,text),
  public.transaction_policy_gate_ready(uuid,uuid,text),
  public.my_transaction_policy_applications(uuid),
  public.save_company_transaction_policy(jsonb),
  public.set_company_transaction_policy_active(uuid,boolean),
  public.sync_my_transaction_policies(uuid)
from public,anon;

grant execute on function
  public.transaction_policy_gate_snapshot(uuid,uuid,text),
  public.my_transaction_policy_applications(uuid),
  public.save_company_transaction_policy(jsonb),
  public.set_company_transaction_policy_active(uuid,boolean),
  public.sync_my_transaction_policies(uuid)
to authenticated;

revoke execute on function
  public.transaction_policy_context(uuid,uuid),
  public.transaction_policy_gate_milestone(uuid,text),
  public.company_transaction_policy_matches(uuid,uuid,uuid),
  public.transaction_policy_sync_approval_chain(uuid,uuid,text),
  public.apply_company_transaction_policies(uuid,uuid),
  public.apply_transaction_policies_after_milestones(),
  public.transaction_policy_gate_ready(uuid,uuid,text)
from authenticated;

commit;
