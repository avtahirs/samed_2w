import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('Credit catalog prices the main Faz 1 value actions',()=>{
  const sql=read('supabase/migrations/067_credit_billing_engine.sql')
  for(const [action,credits] of [
    ['market.post.publish',10],
    ['market.property.publish',25],
    ['sourcing.project.create',25],
    ['saved.search.create',5],
    ['market.joint_offer.publish',20],
    ['market.bafo.request',15],
    ['connect.session.request',10],
    ['transaction.room.open',40],
    ['work.job.publish',20]
  ]){
    assert.match(sql,new RegExp(action.replaceAll('.','\\.')+"[^\n]*"+credits))
  }
})

test('early access measures nominal usage but charges zero and never blocks existing Faz 1 flows',()=>{
  const sql=read('supabase/migrations/067_credit_billing_engine.sql')
  assert.match(sql,/mode text not null default 'early_access'/)
  assert.match(sql,/charge_value:=0;/)
  assert.match(sql,/reason_value:='early_access_free'/)
  assert.match(sql,/coalesce\(s\.mode,'early_access'\)='commercial'[\s\S]*credit actor is not an active company member/)
  assert.match(sql,/nominal_credits/)
  assert.match(sql,/charged_credits/)
})

test('Unlimited Digital waives catalog actions included in unlimited',()=>{
  const sql=read('supabase/migrations/067_credit_billing_engine.sql')
  assert.match(sql,/a\.plan_code='unlimited_digital' and cat\.included_in_unlimited/)
  assert.match(sql,/reason_value:='included_in_unlimited'/)
})

test('commercial Credit use is atomic idempotent and cannot make balance negative',()=>{
  const sql=read('supabase/migrations/067_credit_billing_engine.sql')
  assert.match(sql,/idempotency_key text not null unique/)
  assert.match(sql,/balance_credits>=charge_value/)
  assert.match(sql,/insufficient WEONDU Credit/)
  assert.match(sql,/if existing\.id is not null then return existing\.charged_credits/)
})

test('Credit metering is attached to core Faz 1 actions',()=>{
  const sql=read('supabase/migrations/067_credit_billing_engine.sql')
  for(const trigger of [
    'trg_meter_market_post_credit','trg_meter_sourcing_project_credit',
    'trg_meter_saved_search_credit','trg_meter_connect_credit',
    'trg_meter_work_job_credit','trg_meter_bafo_credit',
    'trg_meter_joint_offer_publish_credit','trg_meter_transaction_room_credit'
  ]) assert.match(sql,new RegExp(trigger))
})

test('company center exposes plan balance catalog and recent Credit usage',()=>{
  const page=read('app/firma/page.tsx')
  assert.match(page,/ÜCRETLENDİRME & CREDIT/)
  assert.match(page,/current_company_billing_snapshot/)
  assert.match(page,/Credit Bakiyesi/)
  assert.match(page,/Hangi Aksiyon Kaç Credit/)
  assert.match(page,/Credit Kullanım Geçmişi/)
})

test('admin billing control shows checkout state without collecting raw payment credentials',()=>{
  const page=read('app/admin/ucretlendirme/page.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(page,/Plan, Credit ve Kullanım Motoru/)
  assert.match(page,/adminSetBillingMode/)
  assert.match(page,/adminSetCompanyBillingPlan/)
  assert.match(page,/adminAdjustCompanyCredits/)
  assert.match(actions,/admin_set_billing_mode/)
  assert.match(actions,/admin_set_company_billing_plan/)
  assert.match(actions,/admin_adjust_company_credits/)
  assert.match(page,/Cüzdan & Tahsilat Durumu/)
  assert.match(page,/0,00 TL/)
  assert.doesNotMatch(page,/kart numarası|cvv|cvc|son kullanma/)
})
