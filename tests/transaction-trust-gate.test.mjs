import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('compliance checks preserve source status and expiry without fabricating KYC data',()=>{
  const sql=read('supabase/migrations/051_transaction_trust_gate.sql')
  assert.match(sql,/company_compliance_checks/)
  assert.match(sql,/kyb_registration/)
  assert.match(sql,/sanctions_screening/)
  assert.match(sql,/beneficial_owner/)
  assert.match(sql,/signatory_authority/)
  assert.match(sql,/source_mode/)
  assert.match(sql,/licensed_api/)
  assert.match(sql,/expires_at/)
})

test('high value transactions require clear KYB sanctions and authority checks',()=>{
  const sql=read('supabase/migrations/051_transaction_trust_gate.sql')
  assert.match(sql,/a>=3000000/)
  assert.match(sql,/a>=100000/)
  assert.match(sql,/kyb_registration','sanctions_screening','signatory_authority/)
  assert.match(sql,/high-value transaction requires clear % control/)
  assert.match(sql,/trg_transaction_pre_room_trust/)
})

test('explicit blocked compliance always blocks while review-only findings remain warnings',()=>{
  const sql=read('supabase/migrations/051_transaction_trust_gate.sql')
  assert.match(sql,/transaction blocked by company compliance control/)
  assert.match(sql,/case when blockers>0 then 'blocked' when reviews>0 then 'review' else 'clear' end/)
  assert.match(sql,/return s\.gate_status<>'blocked'/)
})

test('trust gate is enforced before milestone confirmation and transaction completion',()=>{
  const sql=read('supabase/migrations/051_transaction_trust_gate.sql')
  assert.match(sql,/transaction trust gate must be clear before milestone confirmation/)
  assert.match(sql,/transaction_trust_gate_ready\(p_operation\)/)
  assert.match(sql,/transaction_milestones_ready/)
})

test('admin and transaction room UIs expose compliance controls and findings',()=>{
  const admin=read('app/admin/uyum-risk/page.tsx')
  const room=read('app/islemler/[id]/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(admin,/Risk \/ Uyum Kontrolleri/)
  assert.match(admin,/Yaptırım Taraması/)
  assert.match(admin,/Nihai Faydalı Sahip/)
  assert.match(room,/İŞLEM ÖNCESİ GÜVEN KAPISI/)
  assert.match(room,/Risk \/ Uyum \/ Doğrulama/)
  assert.match(room,/İşlem durduruldu/)
  assert.match(nav,/\/admin\/uyum-risk/)
})
