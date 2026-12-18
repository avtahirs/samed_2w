import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('eKYC cannot start until provider adapter is ready',()=>{
  const sql=read('supabase/migrations/178_ekyc_foundation.sql')
  assert.match(sql,/not s\.enabled or not s\.integration_ready or s\.provider_code='none'/)
  assert.match(sql,/provider adapter and secrets are not ready/)
})

test('eKYC result writer is not executable by client roles',()=>{
  const sql=read('supabase/migrations/178_ekyc_foundation.sql')
  assert.match(sql,/revoke execute on function public\.apply_ekyc_result/)
  assert.doesNotMatch(sql,/grant execute on function public\.apply_ekyc_result.*authenticated/s)
})

test('successful eKYC feeds the existing identity trust record',()=>{
  const sql=read('supabase/migrations/178_ekyc_foundation.sql')
  assert.match(sql,/insert into public\.user_identity_checks/)
  assert.match(sql,/case when final_clear then 'clear' else 'review' end/)
  assert.match(sql,/'licensed_api'/)
})

test('raw person identifier is not persisted in eKYC tables',()=>{
  const sql=read('supabase/migrations/178_ekyc_foundation.sql')
  assert.match(sql,/phase1_person_reference_digest/)
  assert.match(sql,/person_reference_hash/)
  assert.doesNotMatch(sql,/tc_kimlik|tckn|national_id/i)
})

test('personal account exposes verification state without exposing provider result mutation',()=>{
  const dashboard=read('app/dashboard/page.tsx')
  const panel=read('components/IdentityVerificationPanel.tsx')
  assert.match(dashboard,/IdentityVerificationPanel/)
  assert.match(panel,/Kimliğimi Doğrula/)
  assert.match(panel,/my_identity_verification_status/)
  assert.doesNotMatch(panel,/apply_ekyc_result/)
})


test('eKYC result application is replay-safe and service-role only',()=>{
  const sql=read('supabase/migrations/178_ekyc_foundation.sql')
  assert.match(sql,/session already finalized/)
  assert.match(sql,/session expired/)
  assert.match(sql,/provider session mismatch/)
  assert.match(sql,/grant execute on function public\.apply_ekyc_result.*service_role/s)
  assert.match(sql,/identity already verified/)
})
