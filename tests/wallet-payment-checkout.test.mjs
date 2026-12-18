import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const base=read('supabase/migrations/140_wallet_payment_checkout_zero.sql')
const security=read('supabase/migrations/141_wallet_checkout_security.sql')
const guard=read('supabase/migrations/142_wallet_zero_grant_guard.sql')
const page=read('app/cuzdan/page.tsx')
const actions=read('app/actions/billing.ts')
const header=read('components/BrandHeader.tsx')

test('wallet checkout supports broad payment channels while current total stays zero',()=>{
  for(const code of ['card','debit_card','mobile_billing','fast_transfer','bank_transfer','qr','digital_wallet']){
    assert.match(base,new RegExp("'"+code+"'"))
  }
  assert.match(base,/checkout_mode text not null default 'preview_zero'/)
  assert.match(base,/total_amount numeric\(14,2\) not null default 0/)
  assert.match(page,/0,00 TL/)
  assert.match(page,/Telefon Faturasına Yansıt|Telefon/)
})

test('zero checkout never calls a payment provider and records selected future method',()=>{
  assert.match(base,/'payment_provider_called',false/)
  assert.match(base,/provider_payment_id/)
  assert.match(base,/provider_reference/)
  assert.match(base,/payment_method text not null/)
  assert.match(page,/gerçek ödeme işlemi yapılmaz/)
})

test('zero credit grant is idempotent and cannot be farmed with multiple operation keys',()=>{
  assert.match(security,/pg_advisory_xact_lock/)
  assert.match(security,/return existing\.id/)
  assert.match(guard,/payment_orders_one_zero_person_uidx/)
  assert.match(guard,/payment_orders_one_zero_company_uidx/)
  assert.match(base,/reason_code,note/)
  assert.match(base,/'grant'/)
})

test('billing profile and document model are ready without pretending a zero lira invoice exists',()=>{
  assert.match(base,/create table if not exists public\.billing_profiles/)
  assert.match(base,/create table if not exists public\.billing_documents/)
  assert.match(base,/not_required_zero_amount/)
  assert.match(page,/0 TL · belge oluşturulmadı/)
  assert.match(actions,/save_billing_profile/)
})

test('company wallet requires billing management authority while personal wallet remains self-service',()=>{
  assert.match(security,/billing\.manage/)
  assert.match(actions,/ownerSchema/)
  assert.match(page,/canCompanyManage/)
  assert.match(page,/owner_kind" value="person"/)
  assert.match(page,/owner_kind" value="company"/)
})

test('wallet is reachable through the authenticated account center',()=>{
  const dashboard=read('app/dashboard/page.tsx')
  assert.match(header,/\{user\s*\?<Link href="\/dashboard"/)
  assert.match(dashboard,/await requireUser\(\)/)
  assert.match(dashboard,/href="\/cuzdan"[^>]*><b>Cüzdan & Faturalama/)
})
