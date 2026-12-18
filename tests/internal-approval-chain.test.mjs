import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('corporate approval chains are private to one company and tied to a milestone gate',()=>{
  const sql=read('supabase/migrations/050_corporate_internal_approval_chain.sql')
  assert.match(sql,/transaction_internal_approval_chains/)
  assert.match(sql,/company_id=public\.current_company_id\(\)/)
  assert.match(sql,/gate_milestone_code/)
  assert.match(sql,/foreign key\(operation_id,gate_milestone_code\)/)
})

test('approval chain supports manager budget legal and final authority steps',()=>{
  const sql=read('supabase/migrations/050_corporate_internal_approval_chain.sql')
  for(const code of ['prepared_by','manager','budget_owner','legal_compliance','final_authority']){
    assert.match(sql,new RegExp(code))
  }
  assert.match(sql,/approver_user_id/)
  assert.match(sql,/approver must be an active company member/)
})

test('approval decisions are sequential and rejection blocks the gate',()=>{
  const sql=read('supabase/migrations/050_corporate_internal_approval_chain.sql')
  assert.match(sql,/order by sort_order/)
  assert.match(sql,/not assigned approver/)
  assert.match(sql,/chain_rejected/)
  assert.match(sql,/internal company approval required before external milestone confirmation/)
  assert.match(sql,/internal_approval_gate_ready/)
})

test('rejected approval chains can be restarted with revision history',()=>{
  const sql=read('supabase/migrations/050_corporate_internal_approval_chain.sql')
  assert.match(sql,/restart_transaction_internal_approval_chain/)
  assert.match(sql,/revision=revision\+1/)
  assert.match(sql,/chain_restarted/)
  assert.match(sql,/previous_revision/)
})

test('UI exposes transaction approval center and personal pending queue',()=>{
  const room=read('app/islemler/[id]/page.tsx')
  const queue=read('app/islemler/onay-bekleyenler/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(room,/İç Onay Zinciri/)
  assert.match(room,/Yönetici onayı/)
  assert.match(room,/Bütçe sahibi/)
  assert.match(room,/Hukuk \/ uyum/)
  assert.match(room,/Nihai şirket onayı/)
  assert.match(queue,/Onay Bekleyenler/)
  assert.match(queue,/my_pending_internal_approvals/)
  assert.match(nav,/\/islemler\/onay-bekleyenler/)
})
