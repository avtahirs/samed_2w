begin;

-- Admin billing settings read access; company users never see global control row directly.
grant select on public.billing_settings to authenticated;

drop policy if exists billing_settings_admin_read on public.billing_settings;
create policy billing_settings_admin_read on public.billing_settings
for select to authenticated using(public.is_admin());

commit;
