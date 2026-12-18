import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const migration=read('supabase/migrations/173_billing_tax_engine.sql')
const wallet=read('app/cuzdan/page.tsx')
const pricing=read('app/ucretlendirme/page.tsx')
const actions=read('app/actions/billing.ts')
const admin=read('app/admin/ucretlendirme/page.tsx')

test('tax engine applies Türkiye VAT and separates service export treatment',()=>{
  assert.match(migration,/turkiye_vat_rate numeric\(5,2\) not null default 20/)
  assert.match(migration,/service_export_b2b/)
  assert.match(migration,/commercial_checkout_blocked/)
})

test('billing profile captures customer tax identity without asking where each service is used',()=>{
  for(const field of ['billing_country_scope','customer_tax_status','foreign_vat_number']){
    assert.match(wallet,new RegExp(field))
    assert.match(actions,new RegExp(field))
  }
  assert.doesNotMatch(wallet,/name="service_use_scope"/)
  assert.doesNotMatch(wallet,/name="service_export_declaration"/)
})

test('pricing and admin surfaces expose tax treatment without pretending all foreign sales are tax free',()=>{
  assert.match(pricing,/<b>TÜRKİYE:<\/b> liste fiyatlarına yürürlükteki KDV ayrıca eklenir/)
  assert.match(pricing,/<b>Yurt dışı B2B:<\/b> hizmet ihracı şartları oluştuğunda TÜRKİYE KDV'si hesaplanmaz/)
  assert.match(pricing,/VAT\/GST/)
  assert.match(admin,/VERGİ MOTORU/)
  assert.match(admin,/turkiye_vat_rate/)
})


test('revenue-type split keeps subscriptions separate from Türkiye-linked commissions',()=>{
  const refined=read('supabase/migrations/174_billing_tax_revenue_type_split.sql')
  assert.match(refined,/platform_subscription/)
  assert.match(refined,/transaction_commission/)
  assert.match(refined,/brokerage/)
  assert.match(refined,/success_fee/)
  assert.match(refined,/tr_transaction_linked/)
  assert.match(refined,/Müşterinin WEONDU üzerinden hangi ülkelerle ticaret yaptığı ayrıca sorulmaz/)
  assert.match(pricing,/komisyon, aracılık ve başarı primi/)
})
