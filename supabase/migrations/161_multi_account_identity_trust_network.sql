begin;

alter table public.profiles add column if not exists account_kind text not null default 'personal';
alter table public.profiles add column if not exists public_identity_mode text not null default 'full';

do $$ begin
  if not exists(select 1 from pg_constraint where conname='profiles_account_kind_check') then
    alter table public.profiles add constraint profiles_account_kind_check check(account_kind in ('personal','company_rep','alias','professional','other'));
  end if;
  if not exists(select 1 from pg_constraint where conname='profiles_public_identity_mode_check') then
    alter table public.profiles add constraint profiles_public_identity_mode_check check(public_identity_mode in ('full','alias','private'));
  end if;
end $$;

create table if not exists public.account_role_assignments(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 role_code text not null, context_type text not null check(context_type in ('global','personal','company','module')),
 company_id uuid references public.companies(id) on delete cascade, module_code text references public.weondu_modules(code) on delete cascade,
 source text not null default 'system' check(source in ('system','user_declared','company_verified','identity_verified','platform_admin')),
 status text not null default 'active' check(status in ('pending','active','suspended','revoked')),
 verified_by uuid references public.profiles(id), assigned_by uuid references public.profiles(id),
 starts_at timestamptz not null default now(), expires_at timestamptz, metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists account_role_assignments_global_uq on public.account_role_assignments(user_id,role_code,context_type) where context_type in ('global','personal');
create unique index if not exists account_role_assignments_company_uq on public.account_role_assignments(user_id,role_code,company_id) where context_type='company';
create unique index if not exists account_role_assignments_module_uq on public.account_role_assignments(user_id,role_code,module_code) where context_type='module';
create index if not exists account_role_assignments_user_idx on public.account_role_assignments(user_id,status);
create index if not exists account_role_assignments_company_idx on public.account_role_assignments(company_id,status) where company_id is not null;

create table if not exists public.account_capabilities(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 capability_code text not null, context_type text not null check(context_type in ('global','personal','company','module')),
 company_id uuid references public.companies(id) on delete cascade, module_code text references public.weondu_modules(code) on delete cascade,
 source text not null default 'system' check(source in ('system','user_declared','company_verified','identity_verified','platform_admin')),
 status text not null default 'active' check(status in ('pending','active','suspended','revoked')),
 verified_by uuid references public.profiles(id), assigned_by uuid references public.profiles(id),
 starts_at timestamptz not null default now(), expires_at timestamptz, metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists account_capabilities_global_uq on public.account_capabilities(user_id,capability_code,context_type) where context_type in ('global','personal');
create unique index if not exists account_capabilities_company_uq on public.account_capabilities(user_id,capability_code,company_id) where context_type='company';
create unique index if not exists account_capabilities_module_uq on public.account_capabilities(user_id,capability_code,module_code) where context_type='module';
create index if not exists account_capabilities_user_idx on public.account_capabilities(user_id,status);
create index if not exists account_capabilities_company_idx on public.account_capabilities(company_id,status) where company_id is not null;

alter table public.account_role_assignments enable row level security;
alter table public.account_capabilities enable row level security;
drop policy if exists account_role_assignments_read on public.account_role_assignments;
create policy account_role_assignments_read on public.account_role_assignments for select to authenticated using(user_id=auth.uid() or public.is_admin());
drop policy if exists account_capabilities_read on public.account_capabilities;
create policy account_capabilities_read on public.account_capabilities for select to authenticated using(user_id=auth.uid() or public.is_admin());
revoke all on public.account_role_assignments from anon;
revoke all on public.account_capabilities from anon;
grant select on public.account_role_assignments to authenticated;
grant select on public.account_capabilities to authenticated;

create or replace function public.trust_endorser_independence_key(p_user uuid)
returns text language sql stable security definer set search_path=public as $$
 select coalesce((select 'person:'||v.person_reference_hash from public.verified_person_accounts v where v.user_id=p_user and v.link_status='verified' limit 1),'user:'||p_user::text)
$$;

create or replace function public.my_account_network()
returns table(user_id uuid,full_name text,platform_role text,account_kind text,public_identity_mode text,company_count integer,is_current boolean,verified_link boolean)
language sql stable security definer set search_path=public as $$
 with me as(select (select v.person_reference_hash from public.verified_person_accounts v where v.user_id=auth.uid() and v.link_status='verified' limit 1) person_key),
 accounts as(
  select p.id,p.full_name,p.role::text platform_role,p.account_kind,p.public_identity_mode,true verified_link
  from public.profiles p join public.verified_person_accounts v on v.user_id=p.id and v.link_status='verified'
  cross join me where me.person_key is not null and v.person_reference_hash=me.person_key and p.is_active
  union all select p.id,p.full_name,p.role::text,p.account_kind,p.public_identity_mode,false from public.profiles p
  where p.id=auth.uid() and p.is_active and not exists(select 1 from public.verified_person_accounts v where v.user_id=p.id and v.link_status='verified')
 )
 select a.id,a.full_name,a.platform_role,a.account_kind,a.public_identity_mode,(select count(*)::integer from public.company_members cm where cm.user_id=a.id),a.id=auth.uid(),a.verified_link
 from accounts a group by a.id,a.full_name,a.platform_role,a.account_kind,a.public_identity_mode,a.verified_link
 order by (a.id=auth.uid()) desc,a.full_name nulls last
$$;

create or replace function public.my_account_roles()
returns table(user_id uuid,role_code text,context_type text,company_id uuid,module_code text,status text,source text)
language sql stable security definer set search_path=public as $$
 select r.user_id,r.role_code,r.context_type,r.company_id,r.module_code,r.status,r.source
 from public.account_role_assignments r join public.my_account_network() a on a.user_id=r.user_id
 where r.status in('pending','active','suspended')
$$;

create or replace function public.my_account_capabilities()
returns table(user_id uuid,capability_code text,context_type text,company_id uuid,module_code text,status text,source text)
language sql stable security definer set search_path=public as $$
 select c.user_id,c.capability_code,c.context_type,c.company_id,c.module_code,c.status,c.source
 from public.account_capabilities c join public.my_account_network() a on a.user_id=c.user_id
 where c.status in('pending','active','suspended')
$$;

create or replace function public.set_account_identity_mode(p_mode text)
returns void language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null or not public.is_active_user() or p_mode not in('full','alias','private') then raise exception 'invalid identity mode'; end if;
 update public.profiles set public_identity_mode=p_mode,updated_at=clock_timestamp() where id=auth.uid();
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(auth.uid(),'public_identity_mode_changed','profile',auth.uid(),jsonb_build_object('public_identity_mode',p_mode));
end $$;

create or replace function public.trust_company_endorsement_signal(p_company uuid)
returns table(endorsement_count integer,qualified_endorsement_count integer,weighted_endorsement_points numeric,reputation_score integer)
language sql stable security definer set search_path=public as $$
 with per_person as (
  select public.trust_endorser_independence_key(e.endorser_user_id) person_key,
    max(public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id))::integer max_weight
  from public.trust_endorsements e
  where e.status='active' and e.target_type='company' and e.target_company_id=p_company
  group by public.trust_endorser_independence_key(e.endorser_user_id)
 )
 select count(*)::integer,count(*) filter(where max_weight>=2)::integer,coalesce(sum(max_weight),0)::numeric,least(100,round(coalesce(sum(max_weight),0)*12)::integer) from per_person
$$;

create or replace function public.trust_professional_endorsement_signal(p_user uuid)
returns table(endorsement_count integer,qualified_endorsement_count integer,weighted_endorsement_points numeric,reputation_score integer,capability_score integer,capability_endorsement_count integer,reference_endorsement_count integer)
language sql stable security definer set search_path=public as $$
 with per_person as (
  select public.trust_endorser_independence_key(e.endorser_user_id) person_key,
   max(public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id))::integer max_weight,
   max(case when e.endorsement_kind='capability' then public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id) else 0 end)::integer max_cap_weight,
   max(case when e.endorsement_kind in ('recommendation','relationship') then public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id) else 0 end)::integer max_ref_weight
  from public.trust_endorsements e where e.status='active' and e.target_type='professional' and e.target_user_id=p_user
  group by public.trust_endorser_independence_key(e.endorser_user_id)
 )
 select count(*)::integer,count(*) filter(where max_weight>=2)::integer,coalesce(sum(max_weight),0)::numeric,
  least(100,round(coalesce(sum(max_ref_weight),0)*18)::integer),
  least(100,round(coalesce(sum(max_cap_weight),0)*20)::integer),
  count(*) filter(where max_cap_weight>0)::integer,count(*) filter(where max_ref_weight>0)::integer
 from per_person
$$;

grant execute on function public.my_account_network(),public.my_account_roles(),public.my_account_capabilities(),public.set_account_identity_mode(text) to authenticated;
revoke execute on function public.my_account_network(),public.my_account_roles(),public.my_account_capabilities(),public.set_account_identity_mode(text) from public,anon;
revoke execute on function public.trust_endorser_independence_key(uuid),public.trust_company_endorsement_signal(uuid),public.trust_professional_endorsement_signal(uuid) from public,anon,authenticated;
grant execute on function public.trust_company_endorsement_signal(uuid),public.trust_professional_endorsement_signal(uuid) to authenticated;

commit;
