import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('market opportunities store normalized HS GTIP and declared trade profile',()=>{
  const sql=read('supabase/migrations/048_trade_data_layer.sql')
  const composer=read('components/OpportunityComposer.tsx')
  const actions=read('app/actions/core.ts')
  for(const field of ['hs_code','origin_country','export_markets']) assert.match(sql,new RegExp(field))
  assert.match(sql,/normalize_hs_code/)
  assert.match(sql,/create_market_post_v6/)
  assert.match(composer,/HS \/ GTİP kodu/)
  assert.match(composer,/Menşe ülkesi/)
  assert.match(actions,/create_market_post_v6/)
})

test('verified external trade signals are isolated from company declarations',()=>{
  const sql=read('supabase/migrations/048_trade_data_layer.sql')
  assert.match(sql,/trade_data_sources/)
  assert.match(sql,/company_trade_signals/)
  assert.match(sql,/licensed_api/)
  assert.match(sql,/public_registry/)
  assert.match(sql,/signal_strength/)
  assert.match(sql,/market_post_trade_snapshot/)
  assert.match(sql,/raw_payload/)
})

test('trade signal administration is platform-permission controlled',()=>{
  const sql=read('supabase/migrations/048_trade_data_layer.sql')
  const admin=read('app/admin/ticaret-verisi/page.tsx')
  const nav=read('components/RoleNav.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(sql,/if not public\.is_admin\(\) then raise exception 'not authorized'/)
  assert.match(admin,/HS \/ GTİP ve Ticaret Sinyalleri/)
  assert.match(nav,/\/admin\/ticaret-verisi/)
  assert.match(actions,/requirePlatformAdmin\('trade\.manage'\)/)
  assert.match(actions,/admin_upsert_company_trade_signal/)
})

test('HS GTIP improves smart alerts and sourcing relevance',()=>{
  const sql=read('supabase/migrations/048_trade_data_layer.sql')
  const sourcing=read('app/firsatlar/tedarik/page.tsx')
  assert.match(sql,/create_saved_search_v3/)
  assert.match(sql,/HS\/GTİP ürün kimliği eşleşiyor/)
  assert.match(sql,/src_hs/)
  assert.match(sql,/company_trade_signals ts/)
  assert.match(sourcing,/HS \/ GTİP kodu/)
})

test('opportunity detail distinguishes declared trade data from verified signal layer',()=>{
  const page=read('app/firsatlar/[id]/page.tsx')
  assert.match(page,/Beyan edilen ihracat pazarları/)
  assert.match(page,/DIŞ TİCARET VERİ KATMANI/)
  assert.match(page,/Doğrulanmış Ticaret Sinyalleri/)
  assert.match(page,/Beyan edilen menşe ve ihracat pazarları ile dış kaynaktan doğrulanan ticaret sinyalleri ayrı tutulur/)
})
