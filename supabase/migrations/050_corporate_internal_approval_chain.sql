begin;

-- WEONDU Corporate Internal Approval Chain
-- Internal company decisions stay private to that company and can gate an external milestone.

create table if not exists public.transaction_internal_approval_chains(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  gate_milestone_code text not null,
  title text not null,
  note text,
  status text not null default 'pending',
  revision integer not null default 1,
  created_by uuid not null references public.profiles(id),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(operation_id,company_id,gate_milestone_code),
  foreign key(operation_id,gate_milestone_code)
    references public.transaction_milestones(operation_id,milestone_code) on delete restrict,
  constraint internal_approval_chain_title check(char_length(title) between 2 and 180),
  constraint internal_approval_chain_note check(note is null or char_length(note)<=3000),
  constraint internal_approval_chain_status check(status in ('pending','approved','rejected')),
  constraint internal_approval_chain_revision check(revision between 1 and 1000)
);

create table if not exists public.transaction_internal_approval_steps(
  id uuid primary key default gen_random_uuid(),
  chain_id uuid not null references public.transaction_internal_approval_chains(id) on delete cascade,
  step_code text not null,
  title text not null,
  sort_order integer not null,
  approver_user_id uuid not null references public.profiles(id),
  status text not null default 'pending',
  decision_comment text,
  decided_at timestamptz,
  updated_at timestamptz not null default now(),
  unique(chain_id,step_code),
  constraint internal_approval_step_code check(step_code in (
    'prepared_by','manager','budget_owner','legal_compliance','final_authority'
  )),
  constraint internal_approval_step_title check(char_length(title) between 2 and 180),
  constraint internal_approval_step_order check(sort_order between 1 and 1000),
  constraint internal_approval_step_status check(status in ('pending','approved','rejected')),
  constraint internal_approval_step_comment check(decision_comment is null or char_length(decision_comment)<=3000),
  constraint internal_approval_step_decision check(
    (status='pending' and decided_at is null)
    or (status in ('approved','rejected') and decided_at is not null)
  )
);

create table if not exists public.transaction_internal_approval_events(
  id uuid primary key default gen_random_uuid(),
  chain_id uuid not null references public.transaction_internal_approval_chains(id) on delete cascade,
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  step_id uuid references public.transaction_internal_approval_steps(id) on delete set null,
  actor_id uuid references public.profiles(id),
  event_type text not null,
  body text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint internal_approval_event_type check(event_type in (
    'chain_created','step_approved','step_rejected','chain_approved','chain_rejected','chain_restarted'
  )),
  constraint internal_approval_event_body check(body is null or char_length(body)<=3000)
);

create index if not exists internal_approval_chain_operation_idx
  on public.transaction_internal_approval_chains(operation_id,company_id,status,updated_at desc);
create index if not exists internal_approval_step_approver_idx
  on public.transaction_internal_approval_steps(approver_user_id,status,updated_at desc);
create index if not exists internal_approval_event_chain_idx
  on public.transaction_internal_approval_events(chain_id,created_at desc);

alter table public.transaction_internal_approval_chains enable row level security;
alter table public.transaction_internal_approval_steps enable row level security;
alter table public.transaction_internal_approval_events enable row level security;

create or replace function public.is_company_approval_admin(p_company uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_active_user() and exists(
    select 1
    from public.company_members cm
    where cm.company_id=p_company
      and cm.user_id=auth.uid()
      and cm.member_role in ('company_admin','provider_admin')
  )
$$;

drop policy if exists internal_approval_chains_read on public.transaction_internal_approval_chains;
create policy internal_approval_chains_read on public.transaction_internal_approval_chains
for select to authenticated using(
  public.is_admin() or company_id=public.current_company_id()
);

drop policy if exists internal_approval_steps_read on public.transaction_internal_approval_steps;
create policy internal_approval_steps_read on public.transaction_internal_approval_steps
for select to authenticated using(
  public.is_admin()
  or exists(
    select 1 from public.transaction_internal_approval_chains c
    where c.id=chain_id and c.company_id=public.current_company_id()
  )
);

drop policy if exists internal_approval_events_read on public.transaction_internal_approval_events;
create policy internal_approval_events_read on public.transaction_internal_approval_events
for select to authenticated using(
  public.is_admin() or company_id=public.current_company_id()
);

revoke all on public.transaction_internal_approval_chains,
  public.transaction_internal_approval_steps,
  public.transaction_internal_approval_events
from anon,authenticated;

grant select on public.transaction_internal_approval_chains,
  public.transaction_internal_approval_steps,
  public.transaction_internal_approval_events
to authenticated;

create or replace function public.company_internal_approval_members()
returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.is_active_user() then raise exception 'company required'; end if;

  return query
  select p.id,p.full_name,p.job_title,cm.member_role
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  where cm.company_id=c and p.is_active
  order by
    case when cm.member_role in ('company_admin','provider_admin') then 0 else 1 end,
    coalesce(p.full_name,''),
    p.id;
end $$;

create or replace function public.assert_internal_approval_member(p_company uuid,p_user uuid)
returns void
language plpgsql stable security definer
set search_path=public
as $$
begin
  if p_user is null or not exists(
    select 1
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id
    where cm.company_id=p_company and cm.user_id=p_user and p.is_active
  ) then raise exception 'approver must be an active company member'; end if;
end $$;

create or replace function public.create_transaction_internal_approval_chain(
  p_operation uuid,
  p_gate_milestone text,
  p_title text,
  p_note text,
  p_manager uuid,
  p_budget_owner uuid,
  p_legal_compliance uuid,
  p_final_authority uuid,
  p_require_manager boolean,
  p_require_budget boolean,
  p_require_legal boolean,
  p_require_final boolean
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  r public.transaction_rooms;
  m public.transaction_milestones;
  v uuid;
  next_user uuid;
  approved_immediately boolean:=false;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_gate_milestone for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.is_company_approval_admin(c)
    or c not in (r.owner_company_id,r.counterparty_company_id)
    or m.milestone_code is null
    or p_gate_milestone='offer_accepted'
    or m.completed_at is not null
  then raise exception 'internal approval chain cannot be created'; end if;

  if (c=r.owner_company_id and m.owner_confirmed_at is not null)
    or (c=r.counterparty_company_id and m.counterparty_confirmed_at is not null)
  then raise exception 'gate milestone already externally confirmed'; end if;

  if exists(
    select 1 from public.transaction_internal_approval_chains
    where operation_id=p_operation and company_id=c and gate_milestone_code=p_gate_milestone
  ) then raise exception 'internal approval chain already exists for this gate'; end if;

  if char_length(trim(coalesce(p_title,''))) not between 2 and 180
    or char_length(coalesce(p_note,''))>3000
  then raise exception 'invalid internal approval chain'; end if;

  if coalesce(p_require_manager,false) then perform public.assert_internal_approval_member(c,p_manager); end if;
  if coalesce(p_require_budget,false) then perform public.assert_internal_approval_member(c,p_budget_owner); end if;
  if coalesce(p_require_legal,false) then perform public.assert_internal_approval_member(c,p_legal_compliance); end if;
  if coalesce(p_require_final,false) then perform public.assert_internal_approval_member(c,p_final_authority); end if;

  insert into public.transaction_internal_approval_chains(
    operation_id,company_id,gate_milestone_code,title,note,status,created_by
  ) values(
    p_operation,c,p_gate_milestone,trim(p_title),nullif(trim(coalesce(p_note,'')),''),'pending',auth.uid()
  ) returning id into v;

  insert into public.transaction_internal_approval_steps(
    chain_id,step_code,title,sort_order,approver_user_id,status,decision_comment,decided_at
  ) values(
    v,'prepared_by','Hazırlayan / Talep Sahibi',10,auth.uid(),'approved','İç onay zinciri oluşturuldu.',clock_timestamp()
  );

  if coalesce(p_require_manager,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'manager','Yönetici Onayı',20,p_manager);
  end if;
  if coalesce(p_require_budget,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'budget_owner','Bütçe Sahibi Onayı',30,p_budget_owner);
  end if;
  if coalesce(p_require_legal,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'legal_compliance','Hukuk / Uyum Onayı',40,p_legal_compliance);
  end if;
  if coalesce(p_require_final,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'final_authority','Nihai Şirket Onayı',50,p_final_authority);
  end if;

  insert into public.transaction_internal_approval_events(
    chain_id,operation_id,company_id,event_type,actor_id,body,metadata
  ) values(
    v,p_operation,c,'chain_created',auth.uid(),'Kurum içi onay zinciri oluşturuldu.',
    jsonb_build_object(
      'gate_milestone',p_gate_milestone,
      'manager_required',coalesce(p_require_manager,false),
      'budget_required',coalesce(p_require_budget,false),
      'legal_required',coalesce(p_require_legal,false),
      'final_required',coalesce(p_require_final,false)
    )
  );

  if not exists(
    select 1 from public.transaction_internal_approval_steps
    where chain_id=v and status='pending'
  ) then
    update public.transaction_internal_approval_chains
    set status='approved',completed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=v;
    approved_immediately:=true;

    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,event_type,actor_id,body
    ) values(v,p_operation,c,'chain_approved',auth.uid(),'Kurum içi onay zinciri tamamlandı.');
  else
    select approver_user_id into next_user
    from public.transaction_internal_approval_steps
    where chain_id=v and status='pending'
    order by sort_order
    limit 1;

    if next_user is not null and next_user<>auth.uid() then
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      values(
        next_user,'internal_approval_required','Kurum içi onayınız bekleniyor',
        trim(p_title)||' için sıranız geldi. İşlem Odası üzerinden karar verebilirsiniz.',
        'transaction_room',p_operation
      );
    end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'internal_approval_chain_created','internal_approval_chain',v,
    jsonb_build_object(
      'operation_id',p_operation,'company_id',c,'gate_milestone',p_gate_milestone,
      'approved_immediately',approved_immediately
    )
  );

  return v;
end $$;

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
  event_name text;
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

  if p_decision='approve' then
    update public.transaction_internal_approval_steps
    set status='approved',
        decision_comment=nullif(trim(coalesce(p_comment,'')),''),
        decided_at=clock_timestamp(),
        updated_at=clock_timestamp()
    where id=s.id;

    event_name:='step_approved';
    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,step_id,event_type,actor_id,body
    ) values(
      c.id,c.operation_id,c.company_id,s.id,event_name,auth.uid(),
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

create or replace function public.restart_transaction_internal_approval_chain(
  p_chain uuid,
  p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c public.transaction_internal_approval_chains;
  next_user uuid;
begin
  select * into c from public.transaction_internal_approval_chains where id=p_chain for update;
  if c.id is null or c.status<>'rejected'
    or not public.is_company_approval_admin(c.company_id)
    or char_length(coalesce(p_note,''))>3000
  then raise exception 'approval chain cannot be restarted'; end if;

  update public.transaction_internal_approval_steps
  set status=case when step_code='prepared_by' then 'approved' else 'pending' end,
      approver_user_id=case when step_code='prepared_by' then auth.uid() else approver_user_id end,
      decision_comment=case when step_code='prepared_by'
        then coalesce(nullif(trim(coalesce(p_note,'')),''),'Yeniden değerlendirme başlatıldı.')
        else null end,
      decided_at=case when step_code='prepared_by' then clock_timestamp() else null end,
      updated_at=clock_timestamp()
  where chain_id=c.id;

  update public.transaction_internal_approval_chains
  set status='pending',
      revision=revision+1,
      note=case when nullif(trim(coalesce(p_note,'')),'') is null then note else trim(p_note) end,
      completed_at=null,
      updated_at=clock_timestamp()
  where id=c.id;

  insert into public.transaction_internal_approval_events(
    chain_id,operation_id,company_id,event_type,actor_id,body,metadata
  ) values(
    c.id,c.operation_id,c.company_id,'chain_restarted',auth.uid(),
    'Kurum içi onay zinciri yeniden değerlendirmeye açıldı.',
    jsonb_build_object('previous_revision',c.revision,'new_revision',c.revision+1,'note',nullif(trim(coalesce(p_note,'')),''))
  );

  select approver_user_id into next_user
  from public.transaction_internal_approval_steps
  where chain_id=c.id and status='pending'
  order by sort_order
  limit 1;

  if next_user is not null and next_user<>auth.uid() then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      next_user,'internal_approval_required','Kurum içi onay yeniden açıldı',
      c.title||' yeniden değerlendirmeye açıldı ve sıranız geldi.',
      'transaction_room',c.operation_id
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=c.operation_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'internal_approval_chain_restarted','internal_approval_chain',c.id,
    jsonb_build_object('revision',c.revision+1,'operation_id',c.operation_id)
  );
end $$;

create or replace function public.internal_approval_gate_ready(
  p_operation uuid,
  p_company uuid,
  p_milestone text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select not exists(
    select 1
    from public.transaction_internal_approval_chains c
    where c.operation_id=p_operation
      and c.company_id=p_company
      and c.gate_milestone_code=p_milestone
      and c.status<>'approved'
  )
$$;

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
    c.id,
    c.operation_id,
    r.module_code,
    c.title,
    c.gate_milestone_code,
    m.title,
    s.id,
    s.step_code,
    s.title,
    c.revision,
    c.created_at
  from public.transaction_internal_approval_chains c
  join public.transaction_rooms r on r.operation_id=c.operation_id
  join public.transaction_milestones m
    on m.operation_id=c.operation_id and m.milestone_code=c.gate_milestone_code
  join public.transaction_internal_approval_steps s on s.chain_id=c.id
  where c.company_id=public.current_company_id()
    and c.status='pending'
    and s.status='pending'
    and s.approver_user_id=auth.uid()
    and not exists(
      select 1 from public.transaction_internal_approval_steps earlier
      where earlier.chain_id=c.id
        and earlier.sort_order<s.sort_order
        and earlier.status<>'approved'
    )
  order by c.updated_at desc,s.sort_order;
$$;

-- Override milestone confirmation to enforce the private corporate gate for the confirming company.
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

  if not public.internal_approval_gate_ready(p_operation,c,p_code)
  then raise exception 'internal company approval required before external milestone confirmation'; end if;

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

revoke execute on function public.is_company_approval_admin(uuid),
  public.company_internal_approval_members(),
  public.assert_internal_approval_member(uuid,uuid),
  public.create_transaction_internal_approval_chain(uuid,text,text,text,uuid,uuid,uuid,uuid,boolean,boolean,boolean,boolean),
  public.decide_transaction_internal_approval_step(uuid,text,text),
  public.restart_transaction_internal_approval_chain(uuid,text),
  public.internal_approval_gate_ready(uuid,uuid,text),
  public.my_pending_internal_approvals()
from public,anon;

grant execute on function public.is_company_approval_admin(uuid),
  public.company_internal_approval_members(),
  public.create_transaction_internal_approval_chain(uuid,text,text,text,uuid,uuid,uuid,uuid,boolean,boolean,boolean,boolean),
  public.decide_transaction_internal_approval_step(uuid,text,text),
  public.restart_transaction_internal_approval_chain(uuid,text),
  public.internal_approval_gate_ready(uuid,uuid,text),
  public.my_pending_internal_approvals()
to authenticated;

revoke execute on function public.assert_internal_approval_member(uuid,uuid) from authenticated;

revoke execute on function public.confirm_transaction_milestone(uuid,text) from public,anon;
grant execute on function public.confirm_transaction_milestone(uuid,text) to authenticated;

commit;
