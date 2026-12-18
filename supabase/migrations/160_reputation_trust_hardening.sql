begin;

-- WEONDU Güven Ağı sertleştirme:
-- çalışan kendi şirketini destekleyemez; karşılıklı ağ suistimali sınırlıdır;
-- resmi risk/inceleme kayıtları nihai güven puanını yukarıda tutamaz.

drop policy if exists trust_endorsements_direct_read_denied on public.trust_endorsements;
create policy trust_endorsements_direct_read_denied on public.trust_endorsements
for select to anon,authenticated using(false);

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

    if actor_company=p_target
       or exists(select 1 from public.company_members cm where cm.company_id=p_target and cm.user_id=actor_user)
    then raise exception 'a company member cannot endorse their own company'; end if;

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

create or replace function public.trust_company_risk_cap(p_company uuid,p_score integer)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare
  has_block boolean;
  has_review boolean;
begin
  if p_score is null then return null; end if;

  select exists(
    select 1 from public.company_compliance_checks c
    where c.company_id=p_company and c.status='blocked'
      and (c.expires_at is null or c.expires_at>clock_timestamp())
  ) into has_block;

  select
    exists(
      select 1 from public.company_compliance_checks c
      where c.company_id=p_company and c.status='review'
        and (c.expires_at is null or c.expires_at>clock_timestamp())
    )
    or exists(
      select 1 from public.company_category_verifications cv
      where cv.company_id=p_company and cv.status='failed'
        and (cv.expires_at is null or cv.expires_at>clock_timestamp())
    )
  into has_review;

  if has_block then return least(p_score,35); end if;
  if has_review then return least(p_score,60); end if;
  return p_score;
end
$$;

create or replace function public.trust_professional_risk_cap(p_user uuid,p_score integer)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare st text;
begin
  if p_score is null then return null; end if;
  st:=public.user_identity_status(p_user);
  if st='blocked' then return least(p_score,35); end if;
  if st in ('review','expired') then return least(p_score,60); end if;
  return p_score;
end
$$;

alter function public.public_company_trust_profile(uuid)
  rename to public_company_trust_profile_base;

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
language sql stable security definer
set search_path=public
as $$
  with base as (
    select * from public.public_company_trust_profile_base(p_company)
  ), scored as (
    select b.*,public.trust_company_risk_cap(p_company,b.overall_score) as capped_score
    from base b
  )
  select
    s.company_id,s.verified_profile,s.capped_score,
    case
      when s.capped_score is null then 'evidence_building'
      when s.capped_score>=85 then 'high'
      when s.capped_score>=70 then 'established'
      when s.capped_score>=55 then 'developing'
      else 'limited'
    end,
    s.evidence_coverage,s.evidence_count,s.identity_authority_score,s.document_compliance_score,
    s.transaction_history_score,s.delivery_performance_score,s.reputation_network_score,
    s.trade_registry_verified,s.tax_registration_verified,s.kyb_clear,s.signatory_clear,
    s.completed_operations,s.performance_cards,s.verified_categories,s.endorsement_count,
    s.qualified_endorsement_count,s.weighted_endorsement_points,s.last_evidence_at
  from scored s
$$;

alter function public.public_professional_trust_profile(uuid)
  rename to public_professional_trust_profile_base;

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
language sql stable security definer
set search_path=public
as $$
  with base as (
    select * from public.public_professional_trust_profile_base(p_user)
  ), scored as (
    select b.*,public.trust_professional_risk_cap(p_user,b.overall_score) as capped_score
    from base b
  )
  select
    s.user_id,s.verified_profile,s.capped_score,
    case
      when s.capped_score is null then 'evidence_building'
      when s.capped_score>=85 then 'high'
      when s.capped_score>=70 then 'established'
      when s.capped_score>=55 then 'developing'
      else 'limited'
    end,
    s.evidence_coverage,s.evidence_count,s.identity_score,s.capability_endorsement_score,
    s.work_history_score,s.reputation_network_score,s.profile_quality_score,s.identity_clear,
    s.capability_endorsements,s.reference_endorsements,s.accepted_work_records,s.endorsement_count,
    s.qualified_endorsement_count,s.weighted_endorsement_points,s.profile_updated_at,s.last_evidence_at
  from scored s
$$;

revoke execute on function public.public_company_trust_profile_base(uuid) from public,anon,authenticated;
revoke execute on function public.public_professional_trust_profile_base(uuid) from public,anon,authenticated;
revoke execute on function public.trust_company_risk_cap(uuid,integer) from public,anon,authenticated;
revoke execute on function public.trust_professional_risk_cap(uuid,integer) from public,anon,authenticated;

revoke execute on function public.public_company_trust_profile(uuid) from public;
revoke execute on function public.public_professional_trust_profile(uuid) from public;
grant execute on function public.public_company_trust_profile(uuid) to anon,authenticated;
grant execute on function public.public_professional_trust_profile(uuid) to anon,authenticated;

commit;
