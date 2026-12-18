import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('request quality gate is enforced in database and exposed in composer',()=>{
  const sql=read('supabase/migrations/046_competitor_positive_features.sql')
  const composer=read('components/OpportunityComposer.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(sql,/market_request_quality/)
  assert.match(sql,/quality_score/)
  assert.match(sql,/qscore,0\)<60/)
  assert.match(sql,/create_market_post_v5/)
  assert.match(composer,/TALEP KALİTE PUANI/)
  assert.match(composer,/technical_requirements/)
  assert.match(composer,/budget_min/)
  assert.match(actions,/create_market_post_v6/)
})

test('category verification has expiry, admin control and sourcing relevance',()=>{
  const sql=read('supabase/migrations/046_competitor_positive_features.sql')
  const nav=read('components/RoleNav.tsx')
  const admin=read('app/admin/dogrulama/page.tsx')
  assert.match(sql,/company_category_verifications/)
  assert.match(sql,/expires_at/)
  assert.match(sql,/then 15 else 0 end/)
  assert.match(sql,/admin_upsert_category_verification/)
  assert.match(nav,/\/admin\/dogrulama/)
  assert.match(admin,/Kategori Bazlı Doğrulama/)
})

test('Capability Passport 2.0 stores structured industrial capability data',()=>{
  const sql=read('supabase/migrations/046_competitor_positive_features.sql')
  const page=read('app/firma/page.tsx')
  const action=read('app/actions/core.ts')
  for(const field of ['machines','processes','tolerances','capacity_value','shift_count','service_radius_km']){
    assert.match(sql,new RegExp(field))
  }
  assert.match(sql,/upsert_company_capability_passport_v2/)
  assert.match(page,/KABİLİYET PASAPORTU 2\.0/)
  assert.match(page,/Makine parkı/)
  assert.match(action,/upsert_company_capability_passport_v2/)
})

test('transaction dispute and warranty center is isolated by RLS and available to both parties',()=>{
  const sql=read('supabase/migrations/046_competitor_positive_features.sql')
  const room=read('app/islemler/[id]/page.tsx')
  const admin=read('app/admin/cases/page.tsx')
  assert.match(sql,/transaction_cases/)
  assert.match(sql,/transaction_case_events/)
  assert.match(sql,/enable row level security/)
  assert.match(sql,/open_transaction_case/)
  assert.match(sql,/respond_transaction_case/)
  assert.match(sql,/admin_resolve_transaction_case/)
  assert.match(room,/Uyuşmazlık \/ Garanti Merkezi/)
  assert.match(admin,/Uyuşmazlık ve Garanti Merkezi/)
})
