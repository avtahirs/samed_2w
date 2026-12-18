begin;

-- The owner-read RLS policy calls platform_owner() as the authenticated session.
-- Keep the helper unavailable to anon/public, but allow authenticated sessions
-- to execute it so the policy can evaluate correctly.
revoke execute on function public.platform_owner() from public,anon;
grant execute on function public.platform_owner() to authenticated;

commit;
