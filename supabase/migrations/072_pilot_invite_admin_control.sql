begin;

grant select on public.pilot_invites to authenticated;

drop policy if exists pilot_invites_admin_read on public.pilot_invites;
create policy pilot_invites_admin_read on public.pilot_invites
for select to authenticated using(public.is_admin());

create or replace function public.admin_set_pilot_invite_active(p_invite uuid,p_active boolean)
returns void
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;

  update public.pilot_invites
  set active=p_active
  where id=p_invite;

  if not found then raise exception 'invite not found'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'pilot_invite_status_changed','pilot_invite',p_invite,
    jsonb_build_object('active',p_active));
end $$;

revoke execute on function public.admin_set_pilot_invite_active(uuid,boolean)
from public,anon,authenticated;
grant execute on function public.admin_set_pilot_invite_active(uuid,boolean)
to authenticated;

commit;
