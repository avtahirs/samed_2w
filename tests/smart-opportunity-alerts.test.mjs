import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('saved searches store smart alert settings',()=>{
  const sql=read('supabase/migrations/047_smart_opportunity_alerts.sql')
  assert.match(sql,/alert_frequency/)
  assert.match(sql,/min_match_score/)
  assert.match(sql,/category text/)
  assert.match(sql,/city text/)
  assert.match(sql,/create_saved_search_v2/)
  assert.match(sql,/update_saved_search_alert_settings/)
})

test('new market posts are matched automatically and deduplicated',()=>{
  const sql=read('supabase/migrations/047_smart_opportunity_alerts.sql')
  assert.match(sql,/opportunity_alert_matches/)
  assert.match(sql,/unique\(saved_search_id,post_id\)/)
  assert.match(sql,/trigger_market_saved_search_alerts/)
  assert.match(sql,/after insert or update of status on public\.market_posts/)
  assert.match(sql,/match_market_post_to_saved_searches/)
})

test('opportunity alerts are explainable and thresholded',()=>{
  const sql=read('supabase/migrations/047_smart_opportunity_alerts.sql')
  assert.match(sql,/evaluate_saved_search_match/)
  assert.match(sql,/Tür eşleşiyor/)
  assert.match(sql,/arama terimi eşleşiyor/)
  assert.match(sql,/Kategori eşleşiyor/)
  assert.match(sql,/Şehir eşleşiyor/)
  assert.match(sql,/score,0\)>=s\.min_match_score/)
})

test('instant and digest delivery paths are available',()=>{
  const sql=read('supabase/migrations/047_smart_opportunity_alerts.sql')
  assert.match(sql,/opportunity_alert/)
  assert.match(sql,/opportunity_alert_digest/)
  assert.match(sql,/dispatch_opportunity_alert_digests/)
  assert.match(sql,/weondu-opportunity-alert-daily/)
  assert.match(sql,/weondu-opportunity-alert-weekly/)
})

test('sourcing UI exposes alert configuration and recent matches',()=>{
  const page=read('app/firsatlar/tedarik/page.tsx')
  const action=read('app/actions/core.ts')
  assert.match(page,/Alarm sıklığı/)
  assert.match(page,/Minimum eşleşme puanı/)
  assert.match(page,/AKILLI FIRSAT ALARMI/)
  assert.match(page,/alert-reasons/)
  assert.match(action,/create_saved_search_v3/)
  assert.match(action,/update_saved_search_alert_settings/)
})
