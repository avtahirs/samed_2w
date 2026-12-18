import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('SmartTag Lite is persisted on market opportunities with bounded manual tags',()=>{
  const sql=read('supabase/migrations/056_smarttag_lite.sql')
  assert.match(sql,/manual_smart_tags text\[\]/)
  assert.match(sql,/smart_tags text\[\]/)
  assert.match(sql,/cardinality\(manual_smart_tags\)<=8/)
  assert.match(sql,/cardinality\(smart_tags\)<=24/)
  assert.match(sql,/trg_market_post_smart_tags/)
})

test('SmartTag Lite is deterministic and based on structured opportunity fields',()=>{
  const sql=read('supabase/migrations/056_smarttag_lite.sql')
  for(const token of [
    'kind','presentation_type','category','hs_code','country','city',
    'origin_country','target_markets','export_markets','commercial_model',
    'lead_time_days','verification_note'
  ]) assert.match(sql,new RegExp(token))
  assert.match(sql,/SmartTag Lite en fazla 8 kullanıcı etiketi/)
})

test('SmartTag Lite contributes to saved-search and sourcing matching',()=>{
  const sql=read('supabase/migrations/056_smarttag_lite.sql')
  assert.match(sql,/array_to_string\(coalesce\(p\.smart_tags/)
  assert.match(sql,/arama terimi \/ SmartTag eşleşiyor/)
  assert.match(sql,/src_tags/)
  assert.match(sql,/unnest\(coalesce\(p\.smart_tags/)
  assert.match(sql,/relevance_score/)
})

test('opportunity composer previews and submits SmartTag Lite',()=>{
  const composer=read('components/OpportunityComposer.tsx')
  const action=read('app/actions/core.ts')
  assert.match(composer,/SmartTag Lite/)
  assert.match(composer,/name="smart_tags"/)
  assert.match(composer,/smartTags=useMemo/)
  assert.match(action,/manualSmartTags/)
  assert.match(action,/set_market_post_manual_smart_tags/)
})

test('Discover searches and renders SmartTag Lite',()=>{
  const feed=read('components/DiscoveryFeed.tsx')
  assert.match(feed,/\.\.\.\(x\.smart_tags\|\|\[\]\)/)
  assert.match(feed,/discover-smarttags/)
  assert.match(feed,/>#\{tag\}</)
})

test('public opportunity detail exposes SmartTag Lite without exposing manual source separately',()=>{
  const sql=read('supabase/migrations/056_smarttag_lite.sql')
  const page=read('app/firsatlar/[id]/page.tsx')
  assert.match(sql,/public_market_post_detail/)
  const publicDetail=sql.slice(sql.indexOf('create function public.public_market_post_detail'),sql.indexOf('drop function if exists public.public_discovery_feed'))
  assert.match(publicDetail,/smart_tags text\[\]/)
  assert.doesNotMatch(publicDetail,/manual_smart_tags/)
  assert.match(page,/SmartTag Lite:/)
})
