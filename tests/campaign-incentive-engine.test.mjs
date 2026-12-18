import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('platform owner has campaign and incentive management center',()=>{
  const owner=read('app/admin/platform-sahibi/page.tsx')
  const page=read('app/admin/platform-sahibi/kampanyalar/page.tsx')
  assert.match(owner,/Kampanyalar & Teşvikler/)
  assert.match(owner,/\/admin\/platform-sahibi\/kampanyalar/)
  assert.match(page,/Kampanya, İndirim ve Credit Yönetimi/)
  assert.match(page,/Teşvik/)
  assert.match(page,/Ödüllendirme/)
  assert.match(page,/Hata \/ Hizmet Telafisi/)
})

test('campaign engine supports discount free period bonus coupon referral and limits',()=>{
  const sql=read('supabase/migrations/145_campaign_incentive_engine.sql')
  for(const token of [
    'subscription_discount_percent','subscription_fixed_price','free_period_days',
    'credit_grant','credit_bonus_percent','action_credit_discount_percent',
    'coupon_code','referral_code','per_target_limit','total_redemption_limit','credit_budget_limit'
  ])assert.match(sql,new RegExp(token))
  assert.match(sql,/admin_campaign_preview/)
  assert.match(sql,/platform_campaign_redemptions/)
})

test('platform owner can grant Credit directly to a person or company with explicit purpose',()=>{
  const sql=read('supabase/migrations/145_campaign_incentive_engine.sql')
  const actions=read('app/actions/core.ts')
  const page=read('app/admin/platform-sahibi/kampanyalar/page.tsx')
  assert.match(sql,/admin_grant_customer_credits/)
  assert.match(sql,/incentive.*reward.*compensation.*campaign.*other/)
  assert.match(actions,/adminGrantCustomerCredits/)
  assert.match(page,/Credit Ver/)
  assert.match(page,/Hata \/ Hizmet Telafisi/)
})

test('campaign and manual grants are audit logged and ledger backed',()=>{
  const sql=read('supabase/migrations/145_campaign_incentive_engine.sql')
  assert.match(sql,/personal_credit_ledger/)
  assert.match(sql,/company_credit_ledger/)
  assert.match(sql,/platform_credit_grants/)
  assert.match(sql,/platform_credit_granted/)
  assert.match(sql,/platform_campaign_applied/)
})
