begin;

create or replace function public.invite_existing_user_to_company(p_email text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  target uuid;
  target_role public.user_role;
  company_is_provider boolean;
  v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;

  select u.id,p.role into target,target_role
  from auth.users u
  join public.profiles p on p.id=u.id
  where lower(u.email)=lower(trim(coalesce(p_email,'')))
    and p.is_active
  limit 1;

  if target is null then raise exception 'active WEONDU account not found'; end if;
  if target=auth.uid() then raise exception 'user is already in your company'; end if;
  if target_role='admin' then raise exception 'platform management account cannot join a company'; end if;
  if exists(select 1 from public.company_members where user_id=target)
  then raise exception 'user already belongs to a company'; end if;

  company_is_provider:=exists(select 1 from public.service_providers where company_id=c);

  -- Unified account model:
  -- Work-only/professional users may be invited to either Business company type.
  -- Existing Business accounts must still match the company's legacy provider/customer class.
  if target_role<>'professional' then
    if company_is_provider and target_role<>'provider' then
      raise exception 'user belongs to an incompatible business account type';
    elsif not company_is_provider and target_role<>'customer' then
      raise exception 'user belongs to an incompatible business account type';
    end if;
  end if;

  insert into public.company_member_invites(
    company_id,target_user_id,email,status,invited_by,expires_at,updated_at
  ) values(
    c,target,lower(trim(p_email)),'pending',auth.uid(),clock_timestamp()+interval '7 days',clock_timestamp()
  )
  on conflict(company_id,target_user_id) where status='pending'
  do update set
    email=excluded.email,
    invited_by=auth.uid(),
    expires_at=clock_timestamp()+interval '7 days',
    updated_at=clock_timestamp()
  returning id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    target,'company_invite','Şirket ekip daveti',
    'Bir WEONDU şirketi sizi ekibine davet etti. Daveti kabul veya reddetmek için Business kurulum ekranını açın.',
    'company_invite',v
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_invited','company_invite',v,
    jsonb_build_object('company_id',c,'user_id',target,'email',lower(trim(p_email)),'unified_account',true)
  );

  return v;
end $$;

commit;