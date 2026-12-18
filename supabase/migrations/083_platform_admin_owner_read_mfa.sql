begin;

drop policy if exists platform_admin_members_owner_read on public.platform_admin_members;
create policy platform_admin_members_owner_read on public.platform_admin_members
for select to authenticated using(
  public.platform_owner()
  and coalesce(auth.jwt()->>'aal','')='aal2'
);

commit;
