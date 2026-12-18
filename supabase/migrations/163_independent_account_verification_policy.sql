begin;

-- WEONDU multi-account identity policy:
-- Identity verification belongs to the login account only.
-- A second account must not be rejected because the same person reference
-- is already present on another independently verified account.

create or replace function public.admin_upsert_user_identity_check_v2(
  p_user uuid,
  p_status text,
  p_source_mode text,
  p_source_provider text,
  p_evidence_summary text,
  p_source_reference text,
  p_checked_at timestamptz,
  p_expires_at timestamptz,
  p_person_reference text default null
)
returns uuid
language plpgsql
security definer
set search_path=public
as $function$
declare
  h text;
begin
  if not public.platform_has_permission('compliance.manage') then
    raise exception 'not authorized';
  end if;

  if p_status='clear' then
    if char_length(trim(coalesce(p_person_reference,''))) not between 12 and 300 then
      raise exception 'stable person verification reference required';
    end if;

    if not exists(select 1 from public.profiles where id=p_user and is_active) then
      raise exception 'invalid identity verification';
    end if;

    h:=encode(public.phase1_person_reference_digest(lower(trim(p_person_reference))),'hex');

    insert into public.verified_person_accounts(
      person_reference_hash,user_id,verified_by,account_kind,is_primary,link_status,link_method
    )
    values(
      h,p_user,auth.uid(),
      (select p.account_kind from public.profiles p where p.id=p_user),
      false,'verified','identity_check'
    )
    on conflict (user_id) do update
    set person_reference_hash=excluded.person_reference_hash,
        verified_by=excluded.verified_by,
        account_kind=excluded.account_kind,
        is_primary=false,
        link_status='verified',
        link_method='identity_check';
  end if;

  return public.admin_upsert_user_identity_check(
    p_user,p_status,p_source_mode,p_source_provider,
    p_evidence_summary,p_source_reference,p_checked_at,p_expires_at
  );
end
$function$;

comment on function public.admin_upsert_user_identity_check_v2(
  uuid,text,text,text,text,text,timestamptz,timestamptz,text
) is
'Verifies one WEONDU login account independently. The same person reference may exist on multiple accounts; verification never enforces one-account-per-person and never merges reputation across accounts.';

commit;
