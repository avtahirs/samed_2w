import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('pricing parameters are stored in billing settings and exposed through a safe public snapshot',()=>{
  const sql=read('supabase/migrations/069_admin_pricing_variables.sql')
  assert.match(sql,/business_monthly_usd/)
  assert.match(sql,/business_yearly_usd/)
  assert.match(sql,/business_included_users/)
  assert.match(sql,/unlimited_monthly_usd/)
  assert.match(sql,/unlimited_yearly_usd/)
  assert.match(sql,/unlimited_included_users/)
  assert.match(sql,/credit_typical_min/)
  assert.match(sql,/credit_typical_max/)
  assert.match(sql,/high_value_threshold_usd/)
  assert.match(sql,/high_value_credit_cap/)
  assert.match(sql,/public_pricing_snapshot/)
  assert.match(sql,/grant execute on function public\.public_pricing_snapshot\(\) to anon,authenticated/)
})

test('only admins can update pricing parameters and Credit action values',()=>{
  const sql=read('supabase/migrations/069_admin_pricing_variables.sql')
  assert.match(sql,/admin_update_pricing_parameters/)
  assert.match(sql,/admin_update_credit_action/)
  assert.match(sql,/if not public\.is_admin\(\) then raise exception 'not authorized'/)
  assert.match(sql,/credit_action_updated/)
  assert.match(sql,/pricing_parameters_updated/)
})

test('admin billing page exposes live pricing and Credit variable controls',()=>{
  const page=read('app/admin/ucretlendirme/page.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(page,/ANA FİYAT PARAMETRELERİ/)
  assert.match(page,/İşlem Başına Credit Değerleri/)
  assert.match(page,/adminUpdatePricingParameters/)
  assert.match(page,/adminUpdateCreditAction/)
  assert.match(actions,/admin_update_pricing_parameters/)
  assert.match(actions,/admin_update_credit_action/)
})

test('public pricing page reads the current database pricing snapshot with code fallback',()=>{
  const page=read('app/ucretlendirme/page.tsx')
  assert.match(page,/public_pricing_snapshot/)
  assert.match(page,/PRICING\.businessAccess\.monthlyUsd/)
  assert.match(page,/business_monthly_usd/)
  assert.match(page,/unlimited_monthly_usd/)
  assert.match(page,/high_value_credit_cap/)
})


test('inactive Credit actions can be seen by admin and do not block business flows',()=>{
  const sql=read('supabase/migrations/070_credit_action_admin_visibility.sql')
  assert.match(sql,/is_active\s*\n\s*or public\.is_admin\(\)/)
  assert.match(sql,/if not cat\.is_active then\s*\n\s*return 0;/)
  assert.match(sql,/reason_value:='action_inactive'/)
})
