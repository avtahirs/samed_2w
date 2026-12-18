-- WEONDU Faz 1 — Kurumsal Ortak Teklif
-- Bir şirket teklifini birden fazla yetkili hazırlayabilir; onay ve yayın ayrı yetkilere bağlanır.
begin;

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('trade.offer_prepare','Ortak Teklif Hazırla','Kurumsal ortak teklif taslağı oluşturabilir ve ticari koşullarını düzenleyebilir.','trade',42),
  ('trade.offer_approve','Ortak Teklif Onayla','Kurumsal ortak teklif taslağını şirket adına onaylayabilir veya reddedebilir.','trade',43)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','trade.offer_prepare'),
  ('manager','trade.offer_approve'),
  ('procurement','trade.offer_prepare'),
  ('final_authority','trade.offer_approve')
on conflict do nothing;

create table if not exists public.market_joint_offer_drafts(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.market_posts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  response_id uuid references public.market_responses(id) on delete set null,
  phase text not null default 'initial' check(phase in ('initial','bafo')),
  status text not null default 'draft' check(status in ('draft','pending_approval','approved','rejected','published','cancelled')),
  revision integer not null default 1 check(revision between 1 and 1000000),
  amount numeric(16,2),
  currency text not null default 'TRY' check(currency in ('TRY','USD','EUR')),
  lead_time_days integer,
  note text,
  requires_separate_approver boolean not null default false,
  created_by uuid not null references public.profiles(id),
  last_edited_by uuid not null references public.profiles(id),
  submitted_for_approval_by uuid references public.profiles(id),
  submitted_for_approval_at timestamptz,
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  published_by uuid references public.profiles(id),
  published_at timestamptz,
  rejected_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint market_joint_offer_amount check(amount is null or amount>0),
  constraint market_joint_offer_lead check(lead_time_days is null or lead_time_days between 0 and 3650),
  constraint market_joint_offer_note check(note is null or char_length(note)<=4000),
  foreign key(company_id,created_by) references public.company_members(company_id,user_id) on delete restrict,
  foreign key(company_id,last_edited_by) references public.company_members(company_id,user_id) on delete restrict
);

create unique index if not exists market_joint_offer_open_unique
  on public.market_joint_offer_drafts(post_id,company_id,phase)
  where status not in ('published','cancelled');

create index if not exists market_joint_offer_company_status_idx
  on public.market_joint_offer_drafts(company_id,status,updated_at desc);

create table if not exists public.market_joint_offer_contributions(
  id uuid primary key default gen_random_uuid(),
  draft_id uuid not null references public.market_joint_offer_drafts(id) on delete cascade,
  revision integer not null,
  user_id uuid not null references public.profiles(id),
  amount numeric(16,2),
  currency text not null,
  lead_time_days integer,
  note text,
  contributed_at timestamptz not null default now()
);

create index if not exists market_joint_offer_contrib_idx
  on public.market_joint_offer_contributions(draft_id,contributed_at desc);

create table if not exists public.market_joint_offer_approvals(
  id uuid primary key default gen_random_uuid(),
  draft_id uuid not null references public.market_joint_offer_drafts(id) on delete cascade,
  revision integer not null,
  approver_user_id uuid not null references public.profiles(id),
  decision text not null check(decision in ('approved','rejected')),
  note text,
  decided_at timestamptz not null default now(),
  unique(draft_id,revision,approver_user_id),
  constraint market_joint_offer_approval_note check(note is null or char_length(note)<=2000)
);

create index if not exists market_joint_offer_approval_idx
  on public.market_joint_offer_approvals(draft_id,revision,decided_at desc);

alter table public.market_joint_offer_drafts enable row level security;
alter table public.market_joint_offer_contributions enable row level security;
alter table public.market_joint_offer_approvals enable row level security;

revoke all on public.market_joint_offer_drafts,public.market_joint_offer_contributions,public.market_joint_offer_approvals
from anon,authenticated;
grant select on public.market_joint_offer_drafts,public.market_joint_offer_contributions,public.market_joint_offer_approvals
to authenticated;

create or replace function public.market_joint_offer_can_access(p_draft uuid,p_user uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.market_joint_offer_drafts d
    where d.id=p_draft
      and d.company_id=public.current_company_id()
      and exists(
        select 1 from public.company_members cm
        where cm.company_id=d.company_id and cm.user_id=p_user
      )
      and (
        public.company_member_is_base_admin(d.company_id,p_user)
        or d.created_by=p_user
        or (
          p_user=auth.uid()
          and (
            public.current_company_has_permission('trade.offer_prepare')
            or public.current_company_has_permission('trade.offer_approve')
            or public.current_company_has_permission('trade.respond')
          )
        )
      )
  )
$$;

drop policy if exists market_joint_offer_drafts_read on public.market_joint_offer_drafts;
create policy market_joint_offer_drafts_read on public.market_joint_offer_drafts
for select to authenticated using(public.market_joint_offer_can_access(id,auth.uid()));

drop policy if exists market_joint_offer_contributions_read on public.market_joint_offer_contributions;
create policy market_joint_offer_contributions_read on public.market_joint_offer_contributions
for select to authenticated using(public.market_joint_offer_can_access(draft_id,auth.uid()));

drop policy if exists market_joint_offer_approvals_read on public.market_joint_offer_approvals;
create policy market_joint_offer_approvals_read on public.market_joint_offer_approvals
for select to authenticated using(public.market_joint_offer_can_access(draft_id,auth.uid()));

create or replace function public.company_member_has_direct_permission_no_admin(
  p_company uuid,p_user uuid,p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select
    public.company_member_is_base_admin(p_company,p_user)
    or exists(
      select 1
      from public.company_member_function_roles mr
      join public.company_function_role_permissions rp on rp.role_code=mr.role_code
      join public.profiles p on p.id=mr.user_id and p.is_active
      where mr.company_id=p_company
        and mr.user_id=p_user
        and rp.permission_code=p_permission
    )
$$;

create or replace function public.create_market_joint_offer(p_post uuid,p_phase text default 'initial')
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  p public.market_posts;
  response public.market_responses;
  existing uuid;
  v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('trade.offer_prepare')
  then raise exception 'trade.offer_prepare permission required'; end if;

  select * into p from public.market_posts where id=p_post and status='active';
  if p.id is null or p.company_id=c then raise exception 'market post not available'; end if;
  if p_phase not in ('initial','bafo') then raise exception 'invalid offer phase'; end if;

  if p_phase='bafo' then
    select * into response
    from public.market_responses
    where post_id=p_post and company_id=c and status='submitted' and response_kind='offer';
    if response.id is null or not exists(
      select 1 from public.market_bafo_requests b
      where b.response_id=response.id and b.status='requested' and b.deadline>=current_date
    ) then raise exception 'active BAFO request required'; end if;
  end if;

  select id into existing
  from public.market_joint_offer_drafts
  where post_id=p_post and company_id=c and phase=p_phase
    and status not in ('published','cancelled')
  order by created_at desc limit 1;

  if existing is not null then return existing; end if;

  insert into public.market_joint_offer_drafts(
    post_id,company_id,response_id,phase,status,amount,currency,lead_time_days,note,
    created_by,last_edited_by
  ) values(
    p_post,c,response.id,p_phase,'draft',
    case when p_phase='bafo' then response.amount else null end,
    case when p_phase='bafo' then response.currency else 'TRY' end,
    case when p_phase='bafo' then response.lead_time_days else null end,
    case when p_phase='bafo' then response.note else null end,
    auth.uid(),auth.uid()
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_joint_offer_created','market_joint_offer',v,
    jsonb_build_object('post_id',p_post,'phase',p_phase,'company_id',c));

  return v;
end $$;

create or replace function public.save_market_joint_offer(
  p_draft uuid,p_amount numeric,p_currency text,p_lead_time_days integer,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare d public.market_joint_offer_drafts; next_revision integer;
begin
  select * into d from public.market_joint_offer_drafts where id=p_draft for update;
  if d.id is null or d.company_id<>public.current_company_id()
     or not public.current_company_has_permission('trade.offer_prepare')
  then raise exception 'trade.offer_prepare permission required'; end if;
  if d.status not in ('draft','rejected') then raise exception 'offer draft is locked for approval or publication'; end if;
  if p_amount is null or p_amount<=0
     or p_currency not in ('TRY','USD','EUR')
     or (p_lead_time_days is not null and p_lead_time_days not between 0 and 3650)
     or char_length(coalesce(p_note,''))>4000
  then raise exception 'invalid joint offer terms'; end if;

  next_revision:=d.revision+1;
  update public.market_joint_offer_drafts set
    amount=p_amount,currency=p_currency,lead_time_days=p_lead_time_days,
    note=nullif(trim(coalesce(p_note,'')),''),
    status='draft',revision=next_revision,last_edited_by=auth.uid(),
    submitted_for_approval_by=null,submitted_for_approval_at=null,
    approved_by=null,approved_at=null,rejected_at=null,updated_at=clock_timestamp()
  where id=p_draft;

  insert into public.market_joint_offer_contributions(
    draft_id,revision,user_id,amount,currency,lead_time_days,note
  ) values(
    p_draft,next_revision,auth.uid(),p_amount,p_currency,p_lead_time_days,
    nullif(trim(coalesce(p_note,'')),'')
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_joint_offer_terms_saved','market_joint_offer',p_draft,
    jsonb_build_object('revision',next_revision,'amount',p_amount,'currency',p_currency));
end $$;

create or replace function public.submit_market_joint_offer_for_approval(p_draft uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare d public.market_joint_offer_drafts; separate_required boolean; approver uuid;
begin
  select * into d from public.market_joint_offer_drafts where id=p_draft for update;
  if d.id is null or d.company_id<>public.current_company_id()
     or not public.current_company_has_permission('trade.offer_prepare')
  then raise exception 'trade.offer_prepare permission required'; end if;
  if d.status<>'draft' or d.amount is null then raise exception 'completed draft required'; end if;

  select exists(
    select 1
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=d.company_id
      and cm.user_id<>auth.uid()
      and public.company_member_has_direct_permission_no_admin(d.company_id,cm.user_id,'trade.offer_approve')
  ) into separate_required;

  update public.market_joint_offer_drafts set
    status='pending_approval',
    requires_separate_approver=separate_required,
    submitted_for_approval_by=auth.uid(),
    submitted_for_approval_at=clock_timestamp(),
    approved_by=null,approved_at=null,rejected_at=null,
    updated_at=clock_timestamp()
  where id=p_draft;

  for approver in
    select cm.user_id
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=d.company_id
      and public.company_member_has_direct_permission_no_admin(d.company_id,cm.user_id,'trade.offer_approve')
      and (not separate_required or cm.user_id<>auth.uid())
  loop
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      approver,'joint_offer_approval','Ortak teklif onayı bekliyor',
      'Şirketiniz adına hazırlanan kurumsal teklif onayınıza gönderildi.',
      'market_joint_offer',p_draft
    );
  end loop;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_joint_offer_submitted_for_approval','market_joint_offer',p_draft,
    jsonb_build_object('revision',d.revision,'requires_separate_approver',separate_required));
end $$;

create or replace function public.decide_market_joint_offer(
  p_draft uuid,p_decision text,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare d public.market_joint_offer_drafts;
begin
  select * into d from public.market_joint_offer_drafts where id=p_draft for update;
  if d.id is null or d.company_id<>public.current_company_id()
     or not public.current_company_has_permission('trade.offer_approve')
  then raise exception 'trade.offer_approve permission required'; end if;
  if d.status<>'pending_approval' then raise exception 'offer is not awaiting approval'; end if;
  if p_decision not in ('approve','reject') or char_length(coalesce(p_note,''))>2000
  then raise exception 'invalid approval decision'; end if;
  if d.requires_separate_approver and d.last_edited_by=auth.uid()
  then raise exception 'offer preparer cannot approve this revision'; end if;

  insert into public.market_joint_offer_approvals(
    draft_id,revision,approver_user_id,decision,note
  ) values(
    d.id,d.revision,auth.uid(),case when p_decision='approve' then 'approved' else 'rejected' end,
    nullif(trim(coalesce(p_note,'')),'')
  )
  on conflict(draft_id,revision,approver_user_id) do update set
    decision=excluded.decision,note=excluded.note,decided_at=clock_timestamp();

  if p_decision='approve' then
    update public.market_joint_offer_drafts set
      status='approved',approved_by=auth.uid(),approved_at=clock_timestamp(),
      rejected_at=null,updated_at=clock_timestamp()
    where id=d.id;

    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'joint_offer_approved','Ortak teklif yayınlanmaya hazır',
      'Şirket onayından geçen kurumsal teklif karşı tarafa gönderilmeye hazır.',
      'market_joint_offer',d.id
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=d.company_id
      and cm.user_id<>auth.uid()
      and public.company_user_has_permission(d.company_id,cm.user_id,'trade.respond');
  else
    update public.market_joint_offer_drafts set
      status='rejected',approved_by=null,approved_at=null,
      rejected_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=d.id;

    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select x.user_id,'joint_offer_rejected','Ortak teklif düzeltmeye gönderildi',
      'Kurumsal teklif onay aşamasından düzeltme talebiyle döndü.',
      'market_joint_offer',d.id
    from (
      select d.created_by as user_id
      union
      select d.last_edited_by
      union
      select d.submitted_for_approval_by
    ) x
    where x.user_id is not null and x.user_id<>auth.uid();
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),
    case when p_decision='approve' then 'market_joint_offer_approved' else 'market_joint_offer_rejected' end,
    'market_joint_offer',d.id,
    jsonb_build_object('revision',d.revision,'note',nullif(trim(coalesce(p_note,'')),''))
  );
end $$;

create or replace function public.publish_market_joint_offer(p_draft uuid)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare d public.market_joint_offer_drafts; response uuid;
begin
  select * into d from public.market_joint_offer_drafts where id=p_draft for update;
  if d.id is null or d.company_id<>public.current_company_id()
     or not public.current_company_has_permission('trade.respond')
  then raise exception 'trade.respond permission required'; end if;
  if d.status<>'approved' or d.amount is null then raise exception 'approved joint offer required'; end if;

  if d.phase='initial' then
    response:=public.submit_market_response(
      d.post_id,'offer',d.amount,d.currency,d.lead_time_days,d.note
    );
    update public.market_joint_offer_drafts
    set response_id=response,status='published',published_by=auth.uid(),
        published_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=d.id;
  else
    if d.response_id is null then raise exception 'BAFO response missing'; end if;
    perform public.submit_market_bafo(
      d.response_id,d.amount,d.currency,d.lead_time_days,d.note
    );
    response:=d.response_id;
    update public.market_joint_offer_drafts
    set status='published',published_by=auth.uid(),
        published_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=d.id;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_joint_offer_published','market_joint_offer',d.id,
    jsonb_build_object('revision',d.revision,'response_id',response,'phase',d.phase));

  return response;
end $$;

create or replace function public.market_joint_offer_snapshot(p_post uuid,p_phase text default 'initial')
returns table(
  draft_id uuid,status text,revision integer,phase text,amount numeric,currency text,lead_time_days integer,note text,
  requires_separate_approver boolean,created_by uuid,last_edited_by uuid,approved_by uuid,
  submitted_for_approval_at timestamptz,approved_at timestamptz,published_at timestamptz,
  can_prepare boolean,can_approve boolean,can_publish boolean,
  contributors jsonb,approvals jsonb
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid; d public.market_joint_offer_drafts;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;

  select * into d
  from public.market_joint_offer_drafts x
  where x.post_id=p_post and x.company_id=c and x.phase=p_phase
  order by x.created_at desc limit 1;

  if d.id is null then return; end if;
  if not public.market_joint_offer_can_access(d.id,auth.uid())
  then raise exception 'not authorized'; end if;

  return query select
    d.id,d.status,d.revision,d.phase,d.amount,d.currency,d.lead_time_days,d.note,
    d.requires_separate_approver,d.created_by,d.last_edited_by,d.approved_by,
    d.submitted_for_approval_at,d.approved_at,d.published_at,
    public.current_company_has_permission('trade.offer_prepare'),
    public.current_company_has_permission('trade.offer_approve'),
    public.current_company_has_permission('trade.respond'),
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id',c.user_id,'full_name',p.full_name,'revision',c.revision,'contributed_at',c.contributed_at
      ) order by c.contributed_at desc)
      from public.market_joint_offer_contributions c
      join public.profiles p on p.id=c.user_id
      where c.draft_id=d.id
    ),'[]'::jsonb),
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id',a.approver_user_id,'full_name',p.full_name,'revision',a.revision,
        'decision',a.decision,'note',a.note,'decided_at',a.decided_at
      ) order by a.decided_at desc)
      from public.market_joint_offer_approvals a
      join public.profiles p on p.id=a.approver_user_id
      where a.draft_id=d.id
    ),'[]'::jsonb);
end $$;

create or replace function public.market_joint_offer_eligible_approvers(p_draft uuid)
returns table(user_id uuid,full_name text,job_title text,is_last_editor boolean)
language plpgsql stable security definer
set search_path=public
as $$
declare d public.market_joint_offer_drafts;
begin
  select * into d from public.market_joint_offer_drafts where id=p_draft;
  if d.id is null or not public.market_joint_offer_can_access(d.id,auth.uid())
  then raise exception 'not authorized'; end if;

  return query
  select cm.user_id,p.full_name,p.job_title,(cm.user_id=d.last_edited_by)
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id and p.is_active
  where cm.company_id=d.company_id
    and public.company_member_has_direct_permission_no_admin(d.company_id,cm.user_id,'trade.offer_approve')
  order by case when cm.user_id=d.last_edited_by then 1 else 0 end,coalesce(p.full_name,'');
end $$;

revoke execute on function
  public.market_joint_offer_can_access(uuid,uuid),
  public.company_member_has_direct_permission_no_admin(uuid,uuid,text)
from public,anon,authenticated;

revoke execute on function
  public.create_market_joint_offer(uuid,text),
  public.save_market_joint_offer(uuid,numeric,text,integer,text),
  public.submit_market_joint_offer_for_approval(uuid),
  public.decide_market_joint_offer(uuid,text,text),
  public.publish_market_joint_offer(uuid),
  public.market_joint_offer_snapshot(uuid,text),
  public.market_joint_offer_eligible_approvers(uuid)
from public,anon;

grant execute on function
  public.create_market_joint_offer(uuid,text),
  public.save_market_joint_offer(uuid,numeric,text,integer,text),
  public.submit_market_joint_offer_for_approval(uuid),
  public.decide_market_joint_offer(uuid,text,text),
  public.publish_market_joint_offer(uuid),
  public.market_joint_offer_snapshot(uuid,text),
  public.market_joint_offer_eligible_approvers(uuid)
to authenticated;

commit;
