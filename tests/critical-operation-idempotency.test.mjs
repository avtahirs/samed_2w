import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const migration=read('supabase/migrations/110_critical_operation_idempotency.sql')+
  '\n'+read('supabase/migrations/111_critical_operation_executor_fix.sql')+
  '\n'+read('supabase/migrations/152_work_video_media.sql')
const core=read('app/actions/core.ts')
const work=read('app/actions/work.ts')
const form=read('components/ActionForm.tsx')

test('critical operations have a durable idempotency receipt',()=>{
  assert.match(migration,/create table if not exists public\.critical_operation_receipts/)
  assert.match(migration,/unique\(actor_user_id,operation_type,operation_key\)/)
  assert.match(migration,/payload_hash text not null/)
  assert.match(migration,/status text not null default 'processing'/)
})

test('same operation key returns the committed result instead of executing twice',()=>{
  assert.match(migration,/pg_advisory_xact_lock/)
  assert.match(migration,/if existing\.status='completed' then\s+return existing\.result/s)
  assert.match(migration,/operation key reused with different payload/)
})

test('critical executor revalidates business rules by calling canonical RPCs',()=>{
  assert.match(migration,/public\.submit_market_response/)
  assert.match(migration,/public\.accept_market_response/)
  assert.match(migration,/public\.complete_market_post/)
  assert.match(migration,/public\.create_connect_session/)
  assert.match(migration,/public\.respond_connect_session/)
  assert.match(migration,/public\.submit_job_application/)
  assert.match(migration,/public\.set_job_application_status/)
})

test('critical Business and Work actions use the idempotent executor',()=>{
  assert.match(core,/p_operation_type:'market\.submit_response'/)
  assert.match(core,/p_operation_type:'market\.accept_response'/)
  assert.match(core,/p_operation_type:'market\.complete'/)
  assert.match(core,/p_operation_type:'connect\.create'/)
  assert.match(core,/p_operation_type:'connect\.respond'/)
  assert.match(work,/execute_work_application_with_video/)
  assert.match(work,/p_operation_type:'work\.application_status'/)
})

test('forms keep one operation key while an uncertain request may be retried',()=>{
  assert.match(form,/name="operation_key"/)
  assert.match(form,/crypto\.randomUUID\(\)/)
  assert.match(form,/if\(result\.success\)\{?setOperationKey\(crypto\.randomUUID\(\)\)/)
})

test('credit charging remains protected by canonical idempotent billing layer',()=>{
  const billing=read('supabase/migrations/067_credit_billing_engine.sql')
  assert.match(billing,/idempotency_key/)
  assert.match(billing,/where idempotency_key=p_idempotency_key/)
})
