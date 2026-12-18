begin;

-- Unified account model: Work-only users can join a company without opening a second account.
-- On acceptance, the same profile gains the legacy Business role required by existing business RPCs,
-- while professional_profiles remains intact and Work stays available to all non-admin users.

create or replace function public.respond_company_member_invite(p_invite uuid,p_decision text)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  i public.company_member_invites;
  target_role public.user_role;
  company_is_provider boolean;
begin
  select * into i from public.company_member_invites where id=p_invite for update;
  if i.id is null or i.target_user_id<>auth.uid() or i.status<>'pending'
  then raise exception 'invite not available'; end if;

  if i.expires_at<=clock_timestamp() then
    update public.company_member_invites
    set status='expired',updated_at=clock_timestamp()
    where id=i.id;
    raise exception 'invite expired';
  end if;

  if p_decision not in ('accept','reject') then raise exception 'invalid invite decision'; end if;

  if p_decision='reject' then
    update public.company_member_invites
    set status='rejected',responded_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=i.id;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(auth.uid(),'company_member_invite_rejected','company_invite',i.id,
      jsonb_build_object('company_id',i.company_id));
    return;
  end if;

  if exists(select 1 from public.company_members where user_id=auth.uid())
  then raise exception 'user already belongs to a company'; end if;

  select role into target_role from public.profiles where id=auth.uid() and is_active for update;
  if target_role is null or target_role='admin'
  then raise exception 'active user required'; end if;

  company_is_provider:=exists(select 1 from public.service_providers where company_id=i.company_id);

  if target_role='professional' then
    update public.profiles
    set role=case when company_is_provider then 'provider'::public.user_role else 'customer'::public.user_role end
    where id=auth.uid();
  elsif company_is_provider and target_role<>'provider' then
    raise exception 'provider company member must use a compatible business account';
  elsif not company_is_provider and target_role<>'customer' then
    raise exception 'business company member must use a compatible business account';
  end if;

  insert into public.company_members(company_id,user_id,member_role)
  values(i.company_id,auth.uid(),'member');

  update public.company_member_invites
  set status='accepted',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=i.id;

  update public.company_member_invites
  set status='cancelled',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where target_user_id=auth.uid() and status='pending' and id<>i.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'company_invite_accepted','Ekip daveti kabul edildi',
    coalesce(p.full_name,'Bir kullanıcı')||' şirket ekibinize katıldı.',
    'company',i.company_id
  from public.company_members cm
  join public.profiles p on p.id=auth.uid()
  where cm.company_id=i.company_id
    and cm.member_role in ('company_admin','provider_admin')
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_invite_accepted','company_invite',i.id,
    jsonb_build_object('company_id',i.company_id,'unified_account',true));
end $$;

-- Repair any pre-existing edge cases from the transition period.
update public.profiles p
set role=case
  when exists(
    select 1
    from public.company_members cm
    join public.service_providers sp on sp.company_id=cm.company_id
    where cm.user_id=p.id
  ) then 'provider'::public.user_role
  else 'customer'::public.user_role
end
where p.role='professional'
  and exists(select 1 from public.company_members cm where cm.user_id=p.id);

commit;