import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('joint offer models draft contribution approval and publication separately',()=>{
  const sql=read('supabase/migrations/058_market_joint_offer_workflow.sql')
  for(const token of [
    'market_joint_offer_drafts',
    'market_joint_offer_contributions',
    'market_joint_offer_approvals',
    'pending_approval','approved','published','rejected'
  ]) assert.match(sql,new RegExp(token))
})

test('joint offer permissions separate preparation approval and publishing',()=>{
  const sql=read('supabase/migrations/058_market_joint_offer_workflow.sql')
  assert.match(sql,/trade\.offer_prepare/)
  assert.match(sql,/trade\.offer_approve/)
  assert.match(sql,/trade\.respond/)
  assert.match(sql,/trade\.offer_prepare permission required/)
  assert.match(sql,/trade\.offer_approve permission required/)
  assert.match(sql,/trade\.respond permission required/)
})

test('joint offer supports multiple company contributors with immutable revision history',()=>{
  const sql=read('supabase/migrations/058_market_joint_offer_workflow.sql')
  assert.match(sql,/revision integer not null/)
  assert.match(sql,/last_edited_by/)
  assert.match(sql,/market_joint_offer_contributions/)
  assert.match(sql,/next_revision:=d\.revision\+1/)
  assert.match(sql,/market_joint_offer_terms_saved/)
})

test('separate approver is required when another eligible approver exists',()=>{
  const sql=read('supabase/migrations/058_market_joint_offer_workflow.sql')
  assert.match(sql,/requires_separate_approver/)
  assert.match(sql,/cm\.user_id<>auth\.uid\(\)/)
  assert.match(sql,/offer preparer cannot approve this revision/)
})

test('approved joint offer publishes into existing initial offer and BAFO flows',()=>{
  const sql=read('supabase/migrations/058_market_joint_offer_workflow.sql')
  assert.match(sql,/public\.submit_market_response/)
  assert.match(sql,/public\.submit_market_bafo/)
  assert.match(sql,/approved joint offer required/)
  assert.match(sql,/market_joint_offer_published/)
})

test('joint offer UI exposes collaborative preparation approval and audit history',()=>{
  const page=read('app/firsatlar/[id]/page.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(page,/Kurumsal Ortak Teklif/)
  assert.match(page,/Kurumsal Ortak BAFO/)
  assert.match(page,/Ayrı onaylayıcı gerekli/)
  assert.match(page,/Şirket Onayına Gönder/)
  assert.match(page,/Teklifi Onayla/)
  assert.match(page,/Katkı geçmişi/)
  assert.match(page,/Onay geçmişi/)
  assert.match(actions,/createMarketJointOffer/)
  assert.match(actions,/saveMarketJointOffer/)
  assert.match(actions,/submitMarketJointOfferForApproval/)
  assert.match(actions,/decideMarketJointOffer/)
  assert.match(actions,/publishMarketJointOffer/)
})
