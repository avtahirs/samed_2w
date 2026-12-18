begin;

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
language plpgsql
stable
security definer
set search_path=public
as $function$
begin
  if p_target_type='company' then
    if not exists(
      select 1
      from public.companies c
      where c.id=p_target and c.is_active
    ) then
      return;
    end if;
  elsif p_target_type='professional' then
    if not public.trust_professional_visible(p_target) then
      return;
    end if;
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
    coalesce(
      e.endorser_account_kind,
      case when e.endorser_company_id is not null then 'company_rep' else 'professional' end
    )::text,
    public.trust_endorser_weight(e.endorser_user_id,e.endorser_company_id),
    case
      when e.basis_type='verified_transaction' then 'Doğrulanmış WEONDU işlemi'
      when e.basis_type='direct_experience' then 'Doğrudan deneyim'
      when e.basis_type='capability_observation' then 'Kabiliyet gözlemi'
      when e.basis_type='company_statement' then 'Şirket beyanı'
      when p_target_type='company' and e.endorser_company_id is not null and exists(
        select 1
        from public.transaction_rooms r
        where r.status='completed'
          and (
            (r.owner_company_id=e.endorser_company_id and r.counterparty_company_id=p_target)
            or
            (r.counterparty_company_id=e.endorser_company_id and r.owner_company_id=p_target)
          )
      ) then 'Tamamlanmış WEONDU işlemi'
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
$function$;

comment on function public.public_trust_endorsements(text,uuid) is
'Returns public trust endorsements for a company or professional profile. Company existence checks use qualified column names to avoid PL/pgSQL output-column ambiguity.';

commit;
