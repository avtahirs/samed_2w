begin;

create or replace function public.connect_identity_media(p_sessions uuid[])
returns table(
  session_id uuid,
  counterparty_company_id uuid,
  counterparty_logo_path text,
  requester_user_id uuid,
  requester_image_path text
)
language plpgsql stable security definer set search_path=public
as $$
declare c uuid:=public.current_company_id();
begin
  if c is null then return; end if;
  return query
  select s.id,
    case when s.requester_company_id=c then s.recipient_company_id else s.requester_company_id end,
    cp.logo_path,s.requested_by,rp.profile_image_path
  from public.connect_sessions s
  join public.companies cp
    on cp.id=case when s.requester_company_id=c then s.recipient_company_id else s.requester_company_id end
  left join public.profiles rp on rp.id=s.requested_by
  where s.id=any(coalesce(p_sessions,'{}'::uuid[]))
    and c in (s.requester_company_id,s.recipient_company_id);
end $$;

grant execute on function public.connect_identity_media(uuid[]) to authenticated;
revoke execute on function public.connect_identity_media(uuid[]) from public,anon;

commit;
