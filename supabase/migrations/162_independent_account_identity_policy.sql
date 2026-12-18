begin;

-- WEONDU hesap politikası:
-- Her login hesabı bağımsız bir kimliktir.
-- Farklı e-posta/ad ile açılan hesaplar otomatik olarak aynı kişiye bağlanmaz.
-- Kimlik doğrulaması bir hesabın özelliğidir; başka hesaplara otomatik taşınmaz.
-- Aynı kişinin birden fazla hesabı olabileceği gibi, WEONDU bunun aynı kişi
-- olduğunu bilmek veya bilmeye çalışmak zorunda değildir.

create or replace function public.trust_endorser_independence_key(p_user uuid)
returns text language sql stable security definer set search_path=public as $$
  select 'account:'||p_user::text
$$;

create or replace function public.my_account_network()
returns table(
  user_id uuid,full_name text,platform_role text,account_kind text,
  public_identity_mode text,company_count integer,is_current boolean,verified_link boolean
)
language sql stable security definer set search_path=public as $$
  select p.id,p.full_name,p.role::text,p.account_kind,p.public_identity_mode,
    (select count(*)::integer from public.company_members cm where cm.user_id=p.id),
    true,
    exists(
      select 1 from public.verified_person_accounts v
      where v.user_id=p.id and v.link_status='verified'
    )
  from public.profiles p
  where p.id=auth.uid() and p.is_active
$$;

comment on function public.my_account_network() is
'Returns only the current WEONDU account. WEONDU does not automatically discover or expose other accounts belonging to the same natural person.';

comment on function public.trust_endorser_independence_key(uuid) is
'Each WEONDU login account is an independent endorsement source. Person-level linking is never assumed for reputation weighting.';

commit;