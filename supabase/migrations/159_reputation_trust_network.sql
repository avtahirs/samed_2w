begin;

-- WEONDU Faz 1 — İtibar ve Güven Ağı
-- İlke: öneri/tasdik tek başına "doğrulanmış" statüsü vermez.
-- Kimlik/şirket doğrulaması ayrı; referans ağı ayrı ve sınırlı ağırlıktadır.

alter table public.professional_profiles
  add column if not exists visibility text not null default 'private';

do $$
begin
  if not exists(
    select 1 from pg_constraint
    where conname='professional_profiles_visibility_check'
      and conrelid='public.professional_profiles'::regclass
  ) then
    alter table public.professional_profiles
      add constraint professional_profiles_visibility_check
      check(visibility in ('private','network','public'));
  end if;
end
$$;

create table if not exists public.trust_endorsements(
  id uuid primary key default gen_random_uuid(),
  endorser_user_id uuid not null references public.profiles(id) on delete cascade,
  endorser_company_id uuid references public.companies(id) on delete cascade,
  target_type text not null check(target_type in ('company','professional')),
  target_company_id uuid references public.companies(id) on delete cascade,
  target_user_id uuid references public.profiles(id) on delete cascade,
  endorsement_kind text not null check(endorsement_kind in ('recommendation','capability','relationship')),
  capability text,
  relationship_type text not null default 'other'
    check(relationship_type in ('customer','supplier','partner','employer','colleague','advisor','other')),
  note text,
  status text not null default 'active' check(status in ('active','revoked')),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  revoked_at timestamptz,
  constraint trust_endorsement_target_exactly_one check(
    (target_type='company' and target_company_id is not null and target_user_id is null)
    or
    (target_type='professional' and target_user_id is not null and target_company_id is null)
  ),
  constraint trust_endorsement_capability check(
    (endorsement_kind='capability' and capability is not null and char_length(trim(capability)) between 2 and 100)
    or
    (endorsement_kind<>'capability' and capability is null)
  ),
  constraint trust_endorsement_note_len check(note is null or char_length(note)<=700)
);

create index if not exists trust_endorsements_company_target_idx
  on public.trust_endorsements(target_company_id,status,created_at desc)
  where target_type='company';

create index if not exists trust_endorsements_professional_target_idx
  on public.trust_endorsements(target_user_id,status,created_at desc)
  where target_type='professional';

create index if not exists trust_endorsements_endorser_idx
  on public.trust_endorsements(endorser_user_id,status,created_at desc);

create unique index if not exists trust_endorsements_active_company_unique
  on public.trust_endorsements(
    endorser_user_id,
    coalesce(endorser_company_id,'00000000-0000-0000-0000-000000000000'::uuid),
    target_company_id,
    endorsement_kind,
    coalesce(lower(capability),'')
  )
  where status='active' and target_type='company';

create unique index if not exists trust_endorsements_active_professional_unique
  on public.trust_endorsements(
    endorser_user_id,
    coalesce(endorser_company_id,'00000000-0000-0000-0000-000000000000'::uuid),
    target_user_id,
    endorsement_kind,
    coalesce(lower(capability),'')
  )
  where status='active' and target_type='professional';

alter table public.trust_endorsements enable row level security;
revoke all on public.trust_endorsements from anon,authenticated;

create or replace function public.trust_professional_visible(p_user uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1
    from public.professional_profiles pp
    join public.profiles p on p.id=pp.user_id and p.is_active
    where pp.user_id=p_user
      and (
        auth.uid()=pp.user_id
        or pp.visibility='public'
        or (pp.visibility='network' and public.is_active_user())
        or exists(
          select 1
          from public.ad_campaigns c
          where c.owner_kind='person'
            and c.owner_user_id=pp.user_id
            and c.subject_type='professional_profile'
            and c.subject_id=pp.user_id
            and c.status='active'
            and c.starts_at<=clock_timestamp()
            and c.ends_at>clock_timestamp()
        )
      )
  )
$$;

create or replace function public.set_professional_profile_visibility(p_visibility text)
returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is null or not public.is_active_user()
     or p_visibility not in ('private','network','public')
     or not exists(select 1 from public.professional_profiles where user_id=auth.uid())
  then raise exception 'invalid professional profile visibility'; end if;

  update public.professional_profiles
  set visibility=p_visibility,updated_at=clock_timestamp()
  where user_id=auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'professional_profile_visibility_changed','professional_profile',auth.uid(),
    jsonb_build_object('visibility',p_visibility));
end
$$;

create or replace function public.public_professional_profile(p_user uuid)
returns table(
  user_id uuid,full_name text,headline text,city text,country text,summary text,skills text[],
  experience_years integer,open_to_work boolean,remote_ok boolean,portfolio_url text,linkedin_url text
)
language sql stable security definer
set search_path=public
as $$
  select pp.user_id,p.full_name,pp.headline,pp.city,pp.country,pp.summary,pp.skills,
    pp.experience_years,pp.open_to_work,pp.remote_ok,pp.portfolio_url,pp.linkedin_url
  from public.professional_profiles pp
  join public.profiles p on p.id=pp.user_id and p.is_active
  where pp.user_id=p_user and public.trust_professional_visible(pp.user_id)
$$;

create or replace function public.trust_endorser_weight(p_user uuid,p_company uuid default null)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare
  w integer:=1;
  completed_count integer:=0;
  avg_perf numeric;
  identity_clear boolean:=false;
  professional_signal boolean:=false;
begin
  if p_user is null or not exists(select 1 from public.profiles where id=p_user and is_active)
  then return 0; end if;

  if p_company is not null then
    if not exists(
      select 1 from public.company_members cm
      join public.companies c on c.id=cm.company_id and c.is_active
      where cm.company_id=p_company and cm.user_id=p_user
    ) then return 0; end if;

    if exists(
      select 1 from public.company_verification_records v
      where v.company_id=p_company
        and v.check_type in ('trade_registry','tax_registration')
        and v.status='verified'
        and (v.expires_at is null or v.expires_at>clock_timestamp())
    ) or exists(
      select 1 from public.company_compliance_checks c
      where c.company_id=p_company and c.check_type='kyb_registration' and c.status='clear'
        and (c.expires_at is null or c.expires_at>clock_timestamp())
    ) then w:=w+1; end if;

    select count(*)::integer into completed_count
    from public.transaction_rooms r
    where r.status='completed'
      and (r.owner_company_id=p_company or r.counterparty_company_id=p_company);
    if completed_count>=3 then w:=w+1; end if;

    select avg((pc.quality_score+pc.delivery_score+pc.communication_score+pc.commercial_score)::numeric/4)
      into avg_perf
    from public.transaction_performance_cards pc
    where pc.evaluated_company_id=p_company;
    if avg_perf>=4 then w:=w+1; end if;

    return least(w,4);
  end if;

  select exists(
    select 1 from public.user_identity_checks i
    where i.user_id=p_user and i.status='clear'
      and (i.expires_at is null or i.expires_at>clock_timestamp())
  ) into identity_clear;
  if identity_clear then w:=w+1; end if;

  select exists(
    select 1 from public.professional_profiles pp
    where pp.user_id=p_user
      and coalesce(pp.experience_years,0)>=3
      and cardinality(coalesce(pp.skills,'{}'::text[]))>=3
  ) into professional_signal;
  if professional_signal then w:=w+1; end if;

  return least(w,3);
end
$$;

create or replace function public.create_trust_endorsement(
  p_target_type text,
  p_target uuid,
  p_kind text,
  p_capability text,
  p_relationship_type text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  actor_user uuid:=auth.uid();
  actor_company uuid;
  normalized_capability text;
  existing_id uuid;
  new_id uuid;
begin
  if actor_user is null or not public.is_active_user()
     or exists(select 1 from public.profiles where id=actor_user and role='admin')
  then raise exception 'active non-admin account required'; end if;

  if p_target_type not in ('company','professional')
     or p_kind not in ('recommendation','capability','relationship')
     or p_relationship_type not in ('customer','supplier','partner','employer','colleague','advisor','other')
     or char_length(coalesce(p_note,''))>700
  then raise exception 'invalid endorsement'; end if;

  normalized_capability:=case
    when p_kind='capability' then nullif(trim(coalesce(p_capability,'')),'')
    else null
  end;

  if p_kind='capability' and (normalized_capability is null or char_length(normalized_capability) not between 2 and 100)
  then raise exception 'capability is required'; end if;

  actor_company:=public.current_company_id();

  if p_target_type='company' then
    if not exists(select 1 from public.companies where id=p_target and is_active)
    then raise exception 'company profile not available'; end if;
    if actor_company=p_target then raise exception 'a company cannot endorse itself'; end if;

    select id into existing_id
    from public.trust_endorsements
    where status='active' and target_type='company'
      and target_company_id=p_target
      and endorser_user_id=actor_user
      and endorser_company_id is not distinct from actor_company
      and endorsement_kind=p_kind
      and capability is not distinct from normalized_capability
    limit 1;
  else
    if p_target=actor_user then raise exception 'a user cannot endorse themselves'; end if;
    if not public.trust_professional_visible(p_target)
    then raise exception 'professional profile not available'; end if;

    select id into existing_id
    from public.trust_endorsements
    where status='active' and target_type='professional'
      and target_user_id=p_target
      and endorser_user_id=actor_user
      and endorser_company_id is not distinct from actor_company
      and endorsement_kind=p_kind
      and capability is not distinct from normalized_capability
    limit 1;
  end if;

  if existing_id is not null then
    update public.trust_endorsements
    set relationship_type=p_relationship_type,
        note=nullif(trim(coalesce(p_note,'')),''),
        updated_at=clock_timestamp()
    where id=existing_id
    returning id into new_id;
  else
    insert into public.trust_endorsements(
      endorser_user_id,endorser_company_id,target_type,target_company_id,target_user_id,
      endorsement_kind,capability,relationship_type,note
    ) values(
      actor_user,actor_company,p_target_type,
      case when p_target_type='company' then p_target else null end,
      case when p_target_type='professional' then p_target else null end,
      p_kind,normalized_capability,p_relationship_type,nullif(trim(coalesce(p_note,'')),'')
    ) returning id into new_id;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(actor_user,'trust_endorsement_created','trust_endorsement',new_id,
    jsonb_build_object(
      'target_type',p_target_type,'target_id',p_target,'kind',p_kind,
      'acting_company_id',actor_company,'relationship_type',p_relationship_type
    ));

  return new_id;
end
$$;

create or replace function public.revoke_trust_endorsement(p_endorsement uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
begin
  update public.trust_endorsements
  set status='revoked',revoked_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=p_endorsement and endorser_user_id=auth.uid() and status='active';

  if not found then raise exception 'endorsement not available'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'trust_endorsement_revoked','trust_endorsement',p_endorsement,'{}'::jsonb);
end
$$;

create or replace function public.public_trust_endorsements(p_target_type text,p_target uuid)
returns table(
  id uuid,
  endorsement_kind text,
  capability text,
  relationship_type text,
  note text,
  endorser_name text,
  endorser_kind text,
  trust_weight integer,
  basis_label text,
  created_at timestamptz,
  can_revoke boolean
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if p_target_type='company' then
    if not exists(select 1 from public.companies where id=p_target and is_active) then return; end if;
  elsif p_target_type='professional' then
    if not public.trust_professional_visible(p_target) then return; end if;
  else
    return;
  end if;

  return query
  select
    e.id,
    e.endorsement_kind,
    e.capability,
    e.relationship_type,
    e.note,
    coalesce(ec.name,ep.full_name,'WEONDU kullanıcısı')::text,
    case when e.endorser_company_id is not null then 'company' else 'professional' end::text,
    public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id),
    case
      when p_target_type='company' and e.endorser_company_id is not null and exists(
        select 1 from public.transaction_rooms r
        where r.status='completed'
          and (
            (r.owner_company_id=e.endorser_company_id and r.counterparty_company_id=p_target)
            or
            (r.counterparty_company_id=e.endorser_company_id and r.owner_company_id=p_target)
          )
      ) then 'Tamamlanmış WEONDU işlemi'
      when p_target_type='professional' and e.endorser_company_id is not null and exists(
        select 1
        from public.job_applications a
        join public.job_postings j on j.id=a.job_id
        where a.applicant_id=p_target and a.status='accepted' and j.company_id=e.endorser_company_id
      ) then 'WEONDU Work kaydı'
      when e.endorser_company_id is not null then 'Doğrulanabilir şirket ilişkisi'
      else 'Kullanıcı referansı'
    end::text,
    e.created_at,
    e.endorser_user_id=auth.uid()
  from public.trust_endorsements e
  left join public.companies ec on ec.id=e.endorser_company_id
  left join public.profiles ep on ep.id=e.endorser_user_id
  where e.status='active'
    and e.target_type=p_target_type
    and (
      (p_target_type='company' and e.target_company_id=p_target)
      or
      (p_target_type='professional' and e.target_user_id=p_target)
    )
  order by
    public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id) desc,
    e.created_at desc;
end
$$;

create or replace function public.public_company_trust_profile(p_company uuid)
returns table(
  company_id uuid,
  verified_profile boolean,
  overall_score integer,
  trust_level text,
  evidence_coverage integer,
  evidence_count integer,
  identity_authority_score integer,
  document_compliance_score integer,
  transaction_history_score integer,
  delivery_performance_score integer,
  reputation_network_score integer,
  trade_registry_verified boolean,
  tax_registration_verified boolean,
  kyb_clear boolean,
  signatory_clear boolean,
  completed_operations integer,
  performance_cards integer,
  verified_categories integer,
  endorsement_count integer,
  qualified_endorsement_count integer,
  weighted_endorsement_points numeric,
  last_evidence_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  trade_ok boolean:=false;
  tax_ok boolean:=false;
  kyb_ok boolean:=false;
  sign_ok boolean:=false;
  identity_score integer:=0;
  compliance_score integer:=0;
  transaction_score integer:=0;
  delivery_score integer:=0;
  reputation_score integer:=0;
  completed_count integer:=0;
  card_count integer:=0;
  category_count integer:=0;
  compliance_clear_count integer:=0;
  other_verified_count integer:=0;
  endorsement_total integer:=0;
  qualified_total integer:=0;
  endorsement_weight numeric:=0;
  avg_delivery numeric;
  coverage integer:=0;
  evidence_total integer:=0;
  weighted_sum numeric:=0;
  weight_total numeric:=0;
  score_value integer;
  level_value text;
  last_at timestamptz;
begin
  if not exists(select 1 from public.companies c where c.id=p_company and c.is_active) then return; end if;

  select exists(
    select 1 from public.company_verification_records v
    where v.company_id=p_company and v.check_type='trade_registry' and v.status='verified'
      and (v.expires_at is null or v.expires_at>clock_timestamp())
  ) into trade_ok;

  select exists(
    select 1 from public.company_verification_records v
    where v.company_id=p_company and v.check_type='tax_registration' and v.status='verified'
      and (v.expires_at is null or v.expires_at>clock_timestamp())
  ) into tax_ok;

  select exists(
    select 1 from public.company_compliance_checks c
    where c.company_id=p_company and c.check_type='kyb_registration' and c.status='clear'
      and (c.expires_at is null or c.expires_at>clock_timestamp())
  ) into kyb_ok;

  select exists(
    select 1 from public.company_compliance_checks c
    where c.company_id=p_company and c.check_type='signatory_authority' and c.status='clear'
      and (c.expires_at is null or c.expires_at>clock_timestamp())
  ) into sign_ok;

  identity_score:=
    (case when trade_ok then 35 else 0 end)+
    (case when tax_ok then 25 else 0 end)+
    (case when kyb_ok then 20 else 0 end)+
    (case when sign_ok then 20 else 0 end);

  select count(*)::integer into compliance_clear_count
  from public.company_compliance_checks c
  where c.company_id=p_company and c.status='clear'
    and (c.expires_at is null or c.expires_at>clock_timestamp());

  select count(*)::integer into category_count
  from public.company_category_verifications cv
  where cv.company_id=p_company and cv.status='verified'
    and (cv.expires_at is null or cv.expires_at>clock_timestamp());

  select count(*)::integer into other_verified_count
  from public.company_verification_records v
  where v.company_id=p_company
    and v.check_type in ('domain','contact','service_provider','document')
    and v.status='verified'
    and (v.expires_at is null or v.expires_at>clock_timestamp());

  compliance_score:=least(100,compliance_clear_count*10+category_count*15+other_verified_count*10);

  select count(*)::integer into completed_count
  from public.transaction_rooms r
  where r.status='completed'
    and (r.owner_company_id=p_company or r.counterparty_company_id=p_company);

  transaction_score:=case
    when completed_count>=10 then 100
    when completed_count>=5 then 88
    when completed_count>=3 then 75
    when completed_count=2 then 60
    when completed_count=1 then 45
    else 0
  end;

  select count(*)::integer,avg(pc.delivery_score::numeric)
    into card_count,avg_delivery
  from public.transaction_performance_cards pc
  where pc.evaluated_company_id=p_company;

  delivery_score:=case when card_count>0 then least(100,round(coalesce(avg_delivery,0)*20)::integer) else 0 end;

  select
    count(*)::integer,
    count(*) filter(where public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id)>=2)::integer,
    coalesce(sum(
      public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id)::numeric *
      case
        when e.endorser_company_id is not null and exists(
          select 1 from public.trust_endorsements rev
          where rev.status='active' and rev.target_type='company'
            and rev.endorser_company_id=p_company
            and rev.target_company_id=e.endorser_company_id
        ) then 0.5
        else 1
      end
    ),0)
  into endorsement_total,qualified_total,endorsement_weight
  from public.trust_endorsements e
  where e.status='active' and e.target_type='company' and e.target_company_id=p_company;

  reputation_score:=least(100,round(endorsement_weight*12)::integer);

  if trade_ok or tax_ok or kyb_ok or sign_ok then
    coverage:=coverage+1;weighted_sum:=weighted_sum+identity_score*30;weight_total:=weight_total+30;
  end if;
  if compliance_clear_count+category_count+other_verified_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+compliance_score*20;weight_total:=weight_total+20;
  end if;
  if completed_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+transaction_score*20;weight_total:=weight_total+20;
  end if;
  if card_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+delivery_score*15;weight_total:=weight_total+15;
  end if;
  if endorsement_total>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+reputation_score*15;weight_total:=weight_total+15;
  end if;

  score_value:=case when coverage>=3 and weight_total>0 then round(weighted_sum/weight_total)::integer else null end;
  level_value:=case
    when score_value is null then 'evidence_building'
    when score_value>=85 then 'high'
    when score_value>=70 then 'established'
    when score_value>=55 then 'developing'
    else 'limited'
  end;

  evidence_total:=
    (case when trade_ok then 1 else 0 end)+(case when tax_ok then 1 else 0 end)+
    compliance_clear_count+category_count+other_verified_count+
    completed_count+card_count+endorsement_total;

  select greatest(
    (select max(v.checked_at) from public.company_verification_records v where v.company_id=p_company),
    (select max(c.checked_at) from public.company_compliance_checks c where c.company_id=p_company),
    (select max(cv.checked_at) from public.company_category_verifications cv where cv.company_id=p_company),
    (select max(r.updated_at) from public.transaction_rooms r where r.owner_company_id=p_company or r.counterparty_company_id=p_company),
    (select max(e.created_at) from public.trust_endorsements e where e.status='active' and e.target_company_id=p_company)
  ) into last_at;

  return query select
    p_company,
    (trade_ok and tax_ok and (kyb_ok or sign_ok)),
    score_value,level_value,coverage,evidence_total,
    identity_score,compliance_score,transaction_score,delivery_score,reputation_score,
    trade_ok,tax_ok,kyb_ok,sign_ok,
    completed_count,card_count,category_count,endorsement_total,qualified_total,endorsement_weight,last_at;
end
$$;

create or replace function public.public_professional_trust_profile(p_user uuid)
returns table(
  user_id uuid,
  verified_profile boolean,
  overall_score integer,
  trust_level text,
  evidence_coverage integer,
  evidence_count integer,
  identity_score integer,
  capability_endorsement_score integer,
  work_history_score integer,
  reputation_network_score integer,
  profile_quality_score integer,
  identity_clear boolean,
  capability_endorsements integer,
  reference_endorsements integer,
  accepted_work_records integer,
  endorsement_count integer,
  qualified_endorsement_count integer,
  weighted_endorsement_points numeric,
  profile_updated_at timestamptz,
  last_evidence_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  identity_ok boolean:=false;
  identity_exists boolean:=false;
  cap_count integer:=0;
  ref_count integer:=0;
  endorsement_total integer:=0;
  qualified_total integer:=0;
  cap_weight numeric:=0;
  ref_weight numeric:=0;
  total_weight numeric:=0;
  accepted_count integer:=0;
  skill_count integer:=0;
  exp_years integer;
  headline_value text;
  summary_value text;
  updated_value timestamptz;
  identity_value integer:=0;
  cap_score integer:=0;
  work_score integer:=0;
  rep_score integer:=0;
  profile_score integer:=0;
  coverage integer:=0;
  evidence_total integer:=0;
  weighted_sum numeric:=0;
  weight_total numeric:=0;
  score_value integer;
  level_value text;
  last_at timestamptz;
begin
  if not public.trust_professional_visible(p_user) then return; end if;

  select exists(
    select 1 from public.user_identity_checks i where i.user_id=p_user
  ) into identity_exists;

  select exists(
    select 1 from public.user_identity_checks i
    where i.user_id=p_user and i.status='clear'
      and (i.expires_at is null or i.expires_at>clock_timestamp())
  ) into identity_ok;

  identity_value:=case when identity_ok then 100 else 0 end;

  select
    cardinality(coalesce(pp.skills,'{}'::text[])),pp.experience_years,pp.headline,pp.summary,pp.updated_at
  into skill_count,exp_years,headline_value,summary_value,updated_value
  from public.professional_profiles pp where pp.user_id=p_user;

  profile_score:=
    (case when coalesce(char_length(trim(headline_value)),0)>=2 then 35 else 0 end)+
    (case when skill_count>=3 then 30 when skill_count>0 then 15 else 0 end)+
    (case when exp_years is not null then 20 else 0 end)+
    (case when coalesce(char_length(trim(summary_value)),0)>=40 then 15 else 0 end);

  select count(*)::integer into accepted_count
  from public.job_applications a
  where a.applicant_id=p_user and a.status='accepted';

  work_score:=case
    when accepted_count>=5 then 100
    when accepted_count>=3 then 85
    when accepted_count=2 then 70
    when accepted_count=1 then 55
    else 0
  end;

  select
    count(*) filter(where e.endorsement_kind='capability')::integer,
    count(*) filter(where e.endorsement_kind in ('recommendation','relationship'))::integer,
    count(*)::integer,
    count(*) filter(where public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id)>=2)::integer,
    coalesce(sum(
      case when e.endorsement_kind='capability' then
        public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id)::numeric *
        case
          when e.endorser_company_id is null and exists(
            select 1 from public.trust_endorsements rev
            where rev.status='active' and rev.target_type='professional'
              and rev.endorser_user_id=p_user
              and rev.target_user_id=e.endorser_user_id
          ) then 0.5 else 1
        end
      else 0 end
    ),0),
    coalesce(sum(
      case when e.endorsement_kind in ('recommendation','relationship') then
        public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id)::numeric *
        case
          when e.endorser_company_id is null and exists(
            select 1 from public.trust_endorsements rev
            where rev.status='active' and rev.target_type='professional'
              and rev.endorser_user_id=p_user
              and rev.target_user_id=e.endorser_user_id
          ) then 0.5 else 1
        end
      else 0 end
    ),0)
  into cap_count,ref_count,endorsement_total,qualified_total,cap_weight,ref_weight
  from public.trust_endorsements e
  where e.status='active' and e.target_type='professional' and e.target_user_id=p_user;

  total_weight:=cap_weight+ref_weight;
  cap_score:=least(100,round(cap_weight*20)::integer);
  rep_score:=least(100,round(ref_weight*18)::integer);

  if identity_exists then
    coverage:=coverage+1;weighted_sum:=weighted_sum+identity_value*35;weight_total:=weight_total+35;
  end if;
  if cap_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+cap_score*25;weight_total:=weight_total+25;
  end if;
  if accepted_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+work_score*20;weight_total:=weight_total+20;
  end if;
  if ref_count>0 then
    coverage:=coverage+1;weighted_sum:=weighted_sum+rep_score*15;weight_total:=weight_total+15;
  end if;

  coverage:=coverage+1;
  weighted_sum:=weighted_sum+profile_score*5;
  weight_total:=weight_total+5;

  score_value:=case when coverage>=3 and weight_total>0 then round(weighted_sum/weight_total)::integer else null end;
  level_value:=case
    when score_value is null then 'evidence_building'
    when score_value>=85 then 'high'
    when score_value>=70 then 'established'
    when score_value>=55 then 'developing'
    else 'limited'
  end;

  evidence_total:=(case when identity_exists then 1 else 0 end)+accepted_count+endorsement_total;

  select greatest(
    (select max(i.checked_at) from public.user_identity_checks i where i.user_id=p_user),
    updated_value,
    (select max(a.updated_at) from public.job_applications a where a.applicant_id=p_user),
    (select max(e.created_at) from public.trust_endorsements e where e.status='active' and e.target_user_id=p_user)
  ) into last_at;

  return query select
    p_user,identity_ok,score_value,level_value,coverage,evidence_total,
    identity_value,cap_score,work_score,rep_score,profile_score,
    identity_ok,cap_count,ref_count,accepted_count,endorsement_total,qualified_total,total_weight,
    updated_value,last_at;
end
$$;

revoke execute on function public.trust_professional_visible(uuid) from public;
revoke execute on function public.trust_endorser_weight(uuid,uuid) from public;
revoke execute on function public.set_professional_profile_visibility(text) from public,anon;
revoke execute on function public.create_trust_endorsement(text,uuid,text,text,text,text) from public,anon;
revoke execute on function public.revoke_trust_endorsement(uuid) from public,anon;
revoke execute on function public.public_trust_endorsements(text,uuid) from public;
revoke execute on function public.public_company_trust_profile(uuid) from public;
revoke execute on function public.public_professional_trust_profile(uuid) from public;

grant execute on function public.set_professional_profile_visibility(text) to authenticated;
grant execute on function public.create_trust_endorsement(text,uuid,text,text,text,text) to authenticated;
grant execute on function public.revoke_trust_endorsement(uuid) to authenticated;
grant execute on function public.public_trust_endorsements(text,uuid) to anon,authenticated;
grant execute on function public.public_company_trust_profile(uuid) to anon,authenticated;
grant execute on function public.public_professional_trust_profile(uuid) to anon,authenticated;
grant execute on function public.public_professional_profile(uuid) to anon,authenticated;

commit;
