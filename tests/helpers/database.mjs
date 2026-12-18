import { PGlite } from '@electric-sql/pglite'
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto'
import { readFile, readdir } from 'node:fs/promises'

export async function database() {
  const db = new PGlite({extensions:{pgcrypto}})
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create schema storage;
    create table auth.users(id uuid primary key, email text, raw_user_meta_data jsonb not null default '{}');
    create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('sub',auth.uid(),'aal',coalesce(nullif(current_setting('request.jwt.claim.aal',true),''),'aal1')) $$;
    create table storage.buckets(id text primary key,name text not null,public boolean not null default false,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text references storage.buckets(id),name text not null,owner_id text,unique(bucket_id,name));
    create function storage.foldername(text) returns text[] language sql immutable as $$ select string_to_array($1,'/') $$;
    alter table storage.objects enable row level security;
    grant usage on schema public,auth,storage to authenticated,anon;
    grant all on storage.objects to authenticated;
    grant select on storage.buckets to authenticated;
    alter default privileges in schema public grant all on tables to authenticated,anon;
    alter default privileges in schema public grant all on sequences to authenticated,anon;
  `)
  const supabaseOnly=new Set([
    '108_durable_system_queue.sql',
    '109_queue_advertising_notifications.sql',
    '112_queue_opportunity_matching.sql',
    '113_queue_transactional_outbox.sql',
    '114_queue_ad_attribution.sql',
    '115_queue_watchdog_and_health.sql',
    '116_queue_admin_reply_notification.sql',
    '117_queue_admin_message_notifications.sql',
    '118_queue_work_application_notifications.sql',
    '119_queue_work_status_notifications.sql',
    '122_queue_instant_opportunity_notifications.sql',
    '123_queue_health_alerts.sql',
    '126_queue_heartbeat_health_alert.sql',
    '127_queue_priority.sql',
    '128_queue_out_of_band_health_alert.sql',
    '129_queue_retention_and_dlq_cleanup.sql',
    '130_queue_capacity_and_receipt_retention.sql',
    '131_queue_type_metrics.sql',
    '132_queue_client_security.sql',
    '133_ad_attribution_async_wrappers.sql',
    '134_queue_worker_lock_and_registry_privacy.sql',
    '135_public_deep_health.sql',
    '136_deep_health_degraded_state.sql',
    '137_queue_canonical_client_idempotency.sql',
    '138_queue_privilege_closure.sql',
    '139_minimize_public_health_surface.sql',
    '125_wire_queue_heartbeat_worker.sql',
    '124_queue_heartbeat.sql',
    '121_wire_opportunity_digest_queue.sql',
    '120_queue_opportunity_digests.sql'
  ])
  for (const name of (await readdir('supabase/migrations')).filter(n=>n.endsWith('.sql')).sort()) {
    if(supabaseOnly.has(name)){
      console.log(`migration SKIP in PGlite (Supabase pgmq/pg_cron): ${name}`)
      continue
    }
    if(name==='161_multi_account_identity_trust_network.sql'){
      await db.exec(await readFile(new URL('../fixtures/legacy-verified-person-schema.sql',import.meta.url),'utf8'))
    }
    let sql=await readFile(`supabase/migrations/${name}`,'utf8')
    if(name==='178_ekyc_foundation.sql'&&sql.includes('\nas $\n')&&sql.includes('\n$;\n')){
      // The archived deployed function has matching dollar quotes. Normalize
      // the two damaged delimiters for this disposable replay only.
      sql=sql.replace('\nas $\n',()=>'\nas $$\n').replace('\n$;\n',()=>'\n$$;\n')
      console.log(`migration ${name}: corrected legacy delimiters for local replay only`)
    }
    await db.exec(sql)
    console.log(`migration OK: ${name}`)
  }
  return db
}

export async function asUser(db, user, sql, params=[], aal='aal2') {
  await db.exec(`set role ${user ? 'authenticated' : 'anon'}`)
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user||''])
  await db.query("select set_config('request.jwt.claim.aal',$1,false)",[aal])
  try { return await db.query(sql,params) } finally { await db.exec('reset role') }
}
