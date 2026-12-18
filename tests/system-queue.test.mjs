import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const queue=read('supabase/migrations/108_durable_system_queue.sql')
const queuedAds=read('supabase/migrations/109_queue_advertising_notifications.sql')
const opportunityQueue=read('supabase/migrations/112_queue_opportunity_matching.sql')
const outbox=read('supabase/migrations/113_queue_transactional_outbox.sql')
const adQueue=read('supabase/migrations/114_queue_ad_attribution.sql')
const digestQueue=read('supabase/migrations/120_queue_opportunity_digests.sql')
const digestWire=read('supabase/migrations/121_wire_opportunity_digest_queue.sql')
const adminReplyQueue=read('supabase/migrations/116_queue_admin_reply_notification.sql')
const adminMessageQueue=read('supabase/migrations/117_queue_admin_message_notifications.sql')
const workApplyQueue=read('supabase/migrations/118_queue_work_application_notifications.sql')
const workStatusQueue=read('supabase/migrations/119_queue_work_status_notifications.sql')
const instantOpportunityQueue=read('supabase/migrations/122_queue_instant_opportunity_notifications.sql')
const healthAlerts=read('supabase/migrations/123_queue_health_alerts.sql')
const queuePriority=read('supabase/migrations/127_queue_priority.sql')
const retention=read('supabase/migrations/129_queue_retention_and_dlq_cleanup.sql')
const capacity=read('supabase/migrations/130_queue_capacity_and_receipt_retention.sql')
const typeMetricsSql=read('supabase/migrations/131_queue_type_metrics.sql')
const clientSecurity=read('supabase/migrations/132_queue_client_security.sql')
const asyncAdWrappers=read('supabase/migrations/133_ad_attribution_async_wrappers.sql')
const workerLock=read('supabase/migrations/134_queue_worker_lock_and_registry_privacy.sql')
const deepHealth=read('supabase/migrations/135_public_deep_health.sql')
const degradedHealth=read('supabase/migrations/136_deep_health_degraded_state.sql')
const clientIdempotency=read('supabase/migrations/137_queue_canonical_client_idempotency.sql')
const queuePrivileges=read('supabase/migrations/138_queue_privilege_closure.sql')
const minimizedHealth=read('supabase/migrations/139_minimize_public_health_surface.sql')

test('durable queue uses Postgres-native pgmq and scheduled processing',()=>{
  assert.match(queue,/create extension if not exists pgmq/)
  assert.match(queue,/create extension if not exists pg_cron/)
  assert.match(queue,/pgmq\.create\('weondu_system'\)/)
  assert.match(queue,/pgmq\.create\('weondu_dead_letter'\)/)
  assert.match(queue,/weondu-system-queue-worker/)
  assert.match(queue,/'10 seconds'/)
})

test('queue registry preserves idempotency status attempts and errors',()=>{
  assert.match(queue,/idempotency_key text not null unique/)
  assert.match(queue,/attempts integer not null default 0/)
  assert.match(queue,/max_attempts integer not null default 5/)
  assert.match(queue,/manual_review/)
  assert.match(queue,/last_error text/)
})

test('queue retries transient failures with bounded backoff then manual review',()=>{
  assert.match(queue,/when 1 then 60/)
  assert.match(queue,/when 2 then 300/)
  assert.match(queue,/when 3 then 1800/)
  assert.match(queue,/else 7200/)
  assert.match(queue,/v_attempt>=j\.max_attempts/)
  assert.match(queue,/queue_name=>'weondu_dead_letter'/)
})

test('queue processing is idempotent for notification creation',()=>{
  assert.match(queue,/source_job_id uuid references public\.system_job_registry/)
  assert.match(queue,/notifications_source_job_unique/)
  assert.match(queue,/on conflict\(source_job_id\).*do nothing/s)
})

test('queue is observable and delegable without owner-only finance permissions',()=>{
  assert.match(queue,/admin_queue_snapshot/)
  assert.match(queue,/admin_retry_system_job/)
  assert.match(queue,/admin_cancel_system_job/)
  assert.match(queue,/'queue\.view','queue\.manage'/)
  const access=read('lib/platform-admin.ts')
  assert.match(access,/'queue\.view','queue\.manage'/)
  const page=read('app/admin/kuyruk/page.tsx')
  assert.match(page,/SİSTEM KUYRUĞU/)
  assert.match(page,/Manuel İnceleme/)
})

test('advertising notifications now use the durable queue',()=>{
  assert.match(queuedAds,/enqueue_notification_job/)
  assert.doesNotMatch(queuedAds,/insert into public\.notifications/)
})

test('sponsored delivery no longer blocks server rendering',()=>{
  const placement=read('components/SponsoredPlacement.tsx')
  assert.match(placement,/'use client'/)
  assert.match(placement,/useEffect/)
  assert.match(placement,/public_active_ad_slots/)
})


test('saved-search opportunity matching runs off the user request path',()=>{
  assert.match(opportunityQueue,/opportunity\.match/)
  assert.match(opportunityQueue,/enqueue_internal_system_job/)
  assert.match(opportunityQueue,/match_market_post_to_saved_searches/)
  assert.doesNotMatch(opportunityQueue,/perform public\.match_market_post_to_saved_searches\(new\.id\)/)
})

test('critical forms hold and retry on reconnect with the same operation key',()=>{
  const form=read('components/ActionForm.tsx')
  const market=read('app/firsatlar/[id]/page.tsx')
  const connect=read('components/ConnectForms.tsx')
  const work=read('app/work/jobs/[id]/page.tsx')
  assert.match(form,/retryOnReconnect/)
  assert.match(form,/window\.addEventListener\('online',retry\)/)
  assert.match(form,/Bağlantı kesildi\. Aynı işlem kimliği korunuyor/)
  assert.match(market,/action=\{submitMarketResponse\} retryOnReconnect/)
  assert.match(market,/action=\{acceptMarketResponse\} retryOnReconnect/)
  assert.match(connect,/action=\{createConnectSession\} retryOnReconnect/)
  assert.match(work,/action=\{applyToWorkJob\} retryOnReconnect/)
})


test('queue uses a transactional outbox so user transactions do not depend on pgmq delivery',()=>{
  assert.match(outbox,/queue_message_sent_at/)
  assert.match(outbox,/dispatch_system_outbox/)
  assert.match(outbox,/for update skip locked/)
  assert.match(outbox,/status in \('queued','retry'\)/)
  assert.match(outbox,/select public\.dispatch_system_outbox\(100\); select public\.process_system_queue\(50\);/)
})

test('retry clears outbox dispatch state instead of pushing directly from the user action',()=>{
  assert.match(outbox,/queue_message_sent_at=null/)
  const retryBody=outbox.slice(outbox.indexOf('create or replace function public.admin_retry_system_job'),outbox.indexOf('create or replace function public.process_system_queue'))
  assert.doesNotMatch(retryBody,/pgmq\.send/)
})


test('advertising attribution can be processed asynchronously without blocking commerce',()=>{
  assert.match(adQueue,/ad\.attribution\.direct/)
  assert.match(adQueue,/ad\.attribution\.market_accept/)
  assert.match(adQueue,/ad\.attribution\.market_transaction/)
  assert.match(adQueue,/ad\.attribution\.work_accept/)
  assert.match(adQueue,/record_attributed_ad_conversion_for_user/)
})


test('daily and weekly opportunity digests are queued instead of doing heavy work in cron',()=>{
  assert.match(digestQueue,/opportunity\.digest/)
  assert.match(digestQueue,/enqueue_opportunity_alert_digest/)
  assert.match(digestWire,/process_opportunity_alert_digest/)
  assert.match(digestWire,/enqueue_opportunity_alert_digest\(''daily''\)/)
  assert.match(digestWire,/enqueue_opportunity_alert_digest\(''weekly''\)/)
})


test('operational notifications are queued instead of blocking core transactions',()=>{
  for(const sql of [adminReplyQueue,adminMessageQueue,workApplyQueue,workStatusQueue,instantOpportunityQueue]){
    assert.match(sql,/enqueue_internal_system_job/)
    assert.match(sql,/notification\.create/)
  }
  assert.doesNotMatch(workApplyQueue,/insert into public\.notifications/)
  assert.doesNotMatch(workStatusQueue,/insert into public\.notifications/)
  assert.doesNotMatch(adminReplyQueue,/insert into public\.notifications/)
  assert.doesNotMatch(adminMessageQueue,/insert into public\.notifications/)
  assert.doesNotMatch(instantOpportunityQueue,/insert into public\.notifications/)
})


test('queue health issues notify the active platform owner without notification storms',()=>{
  assert.match(healthAlerts,/queue_health_alert/)
  assert.match(healthAlerts,/platform_owners/)
  assert.match(healthAlerts,/manual_review/)
  assert.match(healthAlerts,/queue-health-alert:/)
  assert.match(healthAlerts,/\*\/5 \* \* \* \*/)
})


test('queue prioritizes heartbeat and user notifications above heavy digest work',()=>{
  assert.match(queuePriority,/system\.heartbeat' then 100/)
  assert.match(queuePriority,/notification\.create' then 80/)
  assert.match(queuePriority,/opportunity\.match' then 50/)
  assert.match(queuePriority,/opportunity\.digest' then 30/)
  assert.match(queuePriority,/order by priority desc,available_at,created_at/)
})


test('queue lifecycle cleans resolved dead letters and bounded history',()=>{
  assert.match(retention,/clear_system_dead_letter/)
  assert.match(retention,/status<>'manual_review'/)
  assert.match(retention,/archived_at<clock_timestamp\(\)-interval '14 days'/)
  assert.match(retention,/archived_at<clock_timestamp\(\)-interval '90 days'/)
  assert.match(retention,/status in \('completed','cancelled'\)/)
  assert.match(retention,/weondu-system-queue-cleanup/)
})


test('queue keeps active pgmq backlog small and bounds idempotency receipt growth',()=>{
  assert.match(capacity,/dispatch_system_outbox\(50\)/)
  assert.match(capacity,/process_system_queue\(50\)/)
  assert.match(capacity,/critical_operation_receipts/)
  assert.match(capacity,/interval '90 days'/)
})


test('queue captures per-job execution latency and exposes type metrics',()=>{
  assert.match(typeMetricsSql,/last_attempt_duration_ms/)
  assert.match(typeMetricsSql,/capture_system_job_duration/)
  assert.match(typeMetricsSql,/admin_queue_type_metrics/)
  const page=read('app/admin/kuyruk/page.tsx')
  assert.match(page,/İŞ TÜRÜ SAĞLIĞI/)
  assert.match(page,/Ort\. Süre/)
})


test('authenticated clients cannot enqueue arbitrary notifications or internal jobs',()=>{
  assert.match(clientSecurity,/unsupported client queue job/)
  assert.match(clientSecurity,/revoke execute on function public\.enqueue_notification_job/)
  assert.match(clientSecurity,/ad\.attribution\.direct/)
  assert.match(clientSecurity,/invalid offer attribution/)
  assert.match(clientSecurity,/invalid connect attribution/)
  assert.match(clientSecurity,/invalid application attribution/)
  assert.doesNotMatch(clientSecurity,/grant execute on function public\.enqueue_notification_job[\s\S]*to authenticated/)
})


test('legacy advertising attribution RPCs now enqueue instead of doing synchronous attribution work',()=>{
  assert.match(asyncAdWrappers,/record_attributed_ad_conversion/)
  assert.match(asyncAdWrappers,/record_market_response_ad_accept/)
  assert.match(asyncAdWrappers,/record_market_transaction_ad_conversion/)
  assert.match(asyncAdWrappers,/record_job_application_ad_accept/)
  assert.match(asyncAdWrappers,/enqueue_system_job/)
  assert.doesNotMatch(asyncAdWrappers,/insert into public\.ad_events/)
})


test('queue worker prevents overlapping cron cycles and hides internal payloads from ordinary users',()=>{
  assert.match(workerLock,/pg_try_advisory_xact_lock/)
  assert.match(workerLock,/overlap_skipped/)
  assert.match(workerLock,/run_system_queue_cycle/)
  assert.match(workerLock,/using\(public\.platform_has_permission\('queue\.view'\)\)/)
  assert.doesNotMatch(workerLock,/actor_user_id=auth\.uid\(\)/)
})


test('deep health exposes only bounded service health for external monitoring',()=>{
  assert.match(deepHealth,/public_system_health/)
  assert.match(deepHealth,/heartbeat_age_seconds/)
  assert.match(deepHealth,/queue_backlog/)
  assert.match(deepHealth,/manual_attention/)
  const route=read('app/api/health/deep/route.ts')
  assert.match(route,/status:ok\?200:503/)
  assert.match(route,/database:false/)
  assert.doesNotMatch(route,/last_error|payload|user_id|company_id/)
})


test('deep health distinguishes service outage from recoverable queue degradation',()=>{
  assert.match(degradedHealth,/'ok',worker_ok/)
  assert.match(degradedHealth,/'degraded',degraded_value/)
  assert.match(degradedHealth,/queue_length/)
  const route=read('app/api/health/deep/route.ts')
  assert.match(route,/degraded:health\.degraded===true/)
})


test('client queue deduplication uses server-derived business references instead of caller keys',()=>{
  assert.match(clientIdempotency,/canonical_key/)
  assert.match(clientIdempotency,/ad-direct:'\|\|event_type\|\|':'\|\|ref_id/)
  assert.match(clientIdempotency,/ad-market-accept:/)
  assert.match(clientIdempotency,/ad-market-transaction:/)
  assert.match(clientIdempotency,/ad-work-accept:/)
  assert.doesNotMatch(clientIdempotency,/actor_id::text\|\|':'\|\|trim\(p_idempotency_key\)/)
})


test('queue maintenance and digest execution are not callable anonymously',()=>{
  assert.match(queuePrivileges,/revoke execute on function public\.admin_queue_snapshot\(\)/)
  assert.match(queuePrivileges,/grant execute on function public\.admin_queue_snapshot\(\)\s+to authenticated/)
  assert.match(queuePrivileges,/revoke execute on function public\.enqueue_opportunity_alert_digest\(text\)/)
  assert.match(queuePrivileges,/revoke execute on function public\.process_opportunity_alert_digest\(text\)/)
})


test('public deep health does not disclose internal queue volume',()=>{
  const route=read('app/api/health/deep/route.ts')
  assert.match(minimizedHealth,/manual_attention/)
  assert.doesNotMatch(minimizedHealth,/'queue_backlog'/)
  assert.doesNotMatch(route,/queue_backlog/)
})
