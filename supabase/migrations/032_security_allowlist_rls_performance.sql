-- WEONDU Core — security allowlist and RLS performance hardening
-- Historical migrations remain immutable. This migration narrows helper RPC exposure
-- and removes per-row auth.uid() evaluation from active RLS policies.

begin;

drop policy if exists pilot_invites_no_direct_access on public.pilot_invites;
create policy pilot_invites_no_direct_access on public.pilot_invites
for all to anon,authenticated
using (false)
with check (false);

revoke execute on function public.current_company_id() from public,anon;
grant execute on function public.current_company_id() to authenticated;

revoke execute on function public.can_access_transaction_room(uuid) from public,anon;
grant execute on function public.can_access_transaction_room(uuid) to authenticated;

revoke execute on function public.can_view_company_capability(uuid) from public,anon;
grant execute on function public.can_view_company_capability(uuid) to authenticated;

revoke execute on function public.can_view_performance_card(uuid) from public,anon;
grant execute on function public.can_view_performance_card(uuid) to authenticated;

drop policy if exists content_posts_self_read on public.content_posts;
create policy content_posts_self_read on public.content_posts
for select to authenticated
using ((select public.is_active_user()) and (author_user_id=(select auth.uid()) or (select public.is_admin())));

drop policy if exists content_saves_self_read on public.content_saves;
create policy content_saves_self_read on public.content_saves
for select to authenticated
using ((select public.is_active_user()) and user_id=(select auth.uid()));

drop policy if exists job_applications_read on public.job_applications;
create policy job_applications_read on public.job_applications
for select to authenticated
using (
  (select public.is_active_user())
  and (
    applicant_id=(select auth.uid())
    or (select public.is_admin())
    or public.owns_work_job(job_id)
  )
);

drop policy if exists professional_profiles_self_read on public.professional_profiles;
create policy professional_profiles_self_read on public.professional_profiles
for select to authenticated
using ((select public.is_active_user()) and user_id=(select auth.uid()));

drop policy if exists transfer_media_insert on public.transfer_media;
create policy transfer_media_insert on public.transfer_media
for insert to authenticated
with check (
  uploaded_by=(select auth.uid())
  and public.owns_transfer_listing(listing_id)
  and exists(
    select 1 from public.transfer_listings l
    where l.id=transfer_media.listing_id and l.status='pending'
  )
  and public.storage_parent(storage_path)=listing_id
  and exists(
    select 1 from storage.objects o
    where o.bucket_id='transfer-media'
      and o.name=transfer_media.storage_path
      and o.owner_id=((select auth.uid()))::text
  )
);

commit;
