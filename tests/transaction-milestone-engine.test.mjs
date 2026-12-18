import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('milestone engine uses structured module-specific templates',()=>{
  const sql=read('supabase/migrations/049_transaction_milestone_engine.sql')
  assert.match(sql,/transaction_milestones/)
  assert.match(sql,/technical_scope_locked/)
  assert.match(sql,/sample_approval/)
  assert.match(sql,/quality_control_passed/)
  assert.match(sql,/shipment_dispatched/)
  assert.match(sql,/service_accepted/)
  assert.match(sql,/return_inspection/)
  assert.match(sql,/transfer_accepted/)
})

test('milestone progression is server-enforced and sequential',()=>{
  const sql=read('supabase/migrations/049_transaction_milestone_engine.sql')
  assert.match(sql,/previous required milestone must be completed first/)
  assert.match(sql,/responsible party must confirm first/)
  assert.match(sql,/shared milestone document required/)
  assert.match(sql,/downstream_reset/)
  assert.match(sql,/sort_order>m\.sort_order/)
})

test('milestone documents are linked to shared transaction evidence',()=>{
  const sql=read('supabase/migrations/049_transaction_milestone_engine.sql')
  const action=read('app/actions/transaction-room.ts')
  assert.match(sql,/milestone_code text/)
  assert.match(sql,/register_transaction_room_document_v2/)
  assert.match(sql,/milestone evidence must be shared/)
  assert.match(action,/uploadMilestoneDocument/)
  assert.match(action,/register_transaction_room_document_v2/)
})

test('transaction completion is gated by required milestones',()=>{
  const sql=read('supabase/migrations/049_transaction_milestone_engine.sql')
  assert.match(sql,/transaction_milestones_ready/)
  assert.match(sql,/transaction milestones are not complete/)
  assert.match(sql,/complete_market_post/)
  assert.match(sql,/complete_rental_request/)
  assert.match(sql,/complete_transfer_listing/)
  assert.match(sql,/set_repair_status/)
})

test('transaction room UI exposes timeline configuration evidence and dual confirmation',()=>{
  const page=read('app/islemler/[id]/page.tsx')
  assert.match(page,/Milestone \/ Teslim \/ Onay Akışı/)
  assert.match(page,/Aşama koşullarını düzenle/)
  assert.match(page,/Aşamaya belge ekle/)
  assert.match(page,/Aşamayı Onayla/)
  assert.match(page,/Onayımı Geri Al/)
  assert.match(page,/Milestone işlem geçmişi/)
})
