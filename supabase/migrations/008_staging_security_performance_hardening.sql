begin;

-- WEONDU Servis v1.5 staging hardening
-- 1) Trigger helper: fixed search_path prevents object-shadowing risks.
alter function public.touch_updated_at() set search_path = pg_catalog;

-- 2) Internal AI quota table is never directly exposed to client roles.
revoke all on table public.ai_scan_limits from anon, authenticated;
drop policy if exists ai_scan_limits_no_direct_access on public.ai_scan_limits;
create policy ai_scan_limits_no_direct_access
on public.ai_scan_limits
for all
to authenticated
using (false)
with check (false);

-- 3) Future public functions are opt-in, not executable by client roles by default.
alter default privileges for role postgres in schema public
  revoke execute on functions from public, anon, authenticated;

-- 4) RLS init-plan hardening: cache caller identity / caller-only helpers once per statement.
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles
for select to authenticated
using (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
for update to authenticated
using (id = (select auth.uid()) and (select public.is_active_user()))
with check (id = (select auth.uid()));

drop policy if exists companies_update on public.companies;
create policy companies_update on public.companies
for update to authenticated
using (
  public.is_company_member(id)
  and exists (
    select 1 from public.company_members cm
    where cm.company_id = companies.id
      and cm.user_id = (select auth.uid())
      and cm.member_role = any(array['company_admin'::text,'provider_admin'::text])
  )
);

drop policy if exists docs_insert on public.provider_documents;
create policy docs_insert on public.provider_documents
for insert to authenticated
with check (
  provider_id = (select public.provider_id_for_user())
  and status = 'pending'
  and public.storage_parent(storage_path) = provider_id
  and exists (
    select 1 from storage.objects o
    where o.bucket_id = 'provider-docs'
      and o.name = provider_documents.storage_path
      and o.owner_id = ((select auth.uid()))::text
  )
);

drop policy if exists media_insert on public.request_media;
create policy media_insert on public.request_media
for insert to authenticated
with check (
  uploaded_by = (select auth.uid())
  and public.can_message_request(request_id)
  and public.storage_parent(storage_path) = request_id
  and exists (
    select 1 from storage.objects o
    where o.bucket_id = 'request-media'
      and o.name = request_media.storage_path
      and o.owner_id = ((select auth.uid()))::text
  )
);

drop policy if exists cases_insert on public.support_cases;
create policy cases_insert on public.support_cases
for insert to authenticated
with check (
  opened_by = (select auth.uid())
  and public.can_message_request(request_id)
  and status = 'open'
  and warranty_id is null
  and char_length(trim(subject)) between 3 and 200
  and char_length(trim(description)) between 10 and 8000
);

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages
for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and public.can_message_request(request_id)
);

drop policy if exists notifications_read on public.notifications;
create policy notifications_read on public.notifications
for select to authenticated
using (
  (select public.is_active_user())
  and user_id = (select auth.uid())
);

drop policy if exists notifications_update on public.notifications;
create policy notifications_update on public.notifications
for update to authenticated
using (
  (select public.is_active_user())
  and user_id = (select auth.uid())
)
with check (user_id = (select auth.uid()));

drop policy if exists consents_read on public.legal_consents;
create policy consents_read on public.legal_consents
for select to authenticated
using (
  (select public.is_active_user())
  and (user_id = (select auth.uid()) or (select public.is_admin()))
);

drop policy if exists prefs_read on public.notification_preferences;
create policy prefs_read on public.notification_preferences
for select to authenticated
using (
  (select public.is_active_user())
  and user_id = (select auth.uid())
);

drop policy if exists prefs_update on public.notification_preferences;
create policy prefs_update on public.notification_preferences
for update to authenticated
using (
  (select public.is_active_user())
  and user_id = (select auth.uid())
)
with check (
  user_id = (select auth.uid())
  and in_app
);

drop policy if exists ratings_insert on public.provider_ratings;
create policy ratings_insert on public.provider_ratings
for insert to authenticated
with check (
  created_by = (select auth.uid())
  and public.owns_request(request_id)
  and exists (
    select 1 from public.repair_requests r
    where r.id = provider_ratings.request_id
      and r.status = 'completed'::public.request_status
      and r.accepted_provider_id = provider_ratings.provider_id
  )
);

-- 5) Cover foreign keys used by joins / deletes. Existing useful indexes are retained.
create index if not exists idx_audit_logs_actor_id on public.audit_logs(actor_id);
create index if not exists idx_core_operations_created_by on public.core_operations(created_by);
create index if not exists idx_core_operations_module_code on public.core_operations(module_code);
create index if not exists idx_devices_company_id on public.devices(company_id);
create index if not exists idx_job_status_history_changed_by on public.job_status_history(changed_by);
create index if not exists idx_messages_sender_id on public.messages(sender_id);
create index if not exists idx_provider_documents_provider_id on public.provider_documents(provider_id);
create index if not exists idx_provider_module_capabilities_module_code on public.provider_module_capabilities(module_code);
create index if not exists idx_provider_ratings_created_by on public.provider_ratings(created_by);
create index if not exists idx_provider_ratings_provider_id on public.provider_ratings(provider_id);
create index if not exists idx_provider_verification_events_changed_by on public.provider_verification_events(changed_by);
create index if not exists idx_provider_verification_events_provider_id on public.provider_verification_events(provider_id);
create index if not exists idx_quotes_provider_id on public.quotes(provider_id);
create index if not exists idx_repair_jobs_conditional_test_approved_id on public.repair_jobs(conditional_test_approved_id);
create index if not exists idx_repair_jobs_customer_approved_by on public.repair_jobs(customer_approved_by);
create index if not exists idx_repair_jobs_quote_id on public.repair_jobs(quote_id);
create index if not exists idx_repair_requests_operation_company_module on public.repair_requests(operation_id,company_id,module_code);
create index if not exists idx_repair_requests_accepted_provider_id on public.repair_requests(accepted_provider_id);
create index if not exists idx_repair_requests_created_by on public.repair_requests(created_by);
create index if not exists idx_repair_requests_device_id on public.repair_requests(device_id);
create index if not exists idx_request_media_request_id on public.request_media(request_id);
create index if not exists idx_request_media_uploaded_by on public.request_media(uploaded_by);
create index if not exists idx_support_cases_assigned_admin on public.support_cases(assigned_admin);
create index if not exists idx_support_cases_opened_by on public.support_cases(opened_by);
create index if not exists idx_support_cases_request_id on public.support_cases(request_id);
create index if not exists idx_support_cases_warranty_id on public.support_cases(warranty_id);
create index if not exists idx_test_reports_job_id on public.test_reports(job_id);
create index if not exists idx_transactions_provider_id on public.transactions(provider_id);

notify pgrst, 'reload schema';
commit;
