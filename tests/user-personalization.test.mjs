import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('settings exposes optional business interests hobbies and favorite topics',()=>{
  const page=read('app/settings/page.tsx')
  assert.match(page,/İlgi Alanlarım ve Hobilerim/)
  assert.match(page,/name="business_interests"/)
  assert.match(page,/name="hobbies"/)
  assert.match(page,/name="favorite_topics"/)
  assert.match(page,/Bu bölüm zorunlu değildir/)
  assert.match(page,/hobby_weight/)
})

test('personalization preferences are persisted with protected RLS and weighted hobbies',()=>{
  const sql=read('supabase/migrations/145_user_personalization_preferences.sql')
  assert.match(sql,/create table if not exists public\.user_personalization_preferences/)
  assert.match(sql,/hobbies text\[\]/)
  assert.match(sql,/hobby_weight smallint not null default 4/)
  assert.match(sql,/business_weight smallint not null default 3/)
  assert.match(sql,/enable row level security/)
  assert.match(sql,/upsert_user_personalization_preferences/)
})

test('Akış and Keşfet use personalization signals for ranking',()=>{
  const sql=read('supabase/migrations/145_user_personalization_preferences.sql')
  const discovery=read('components/DiscoveryFeed.tsx')
  assert.match(sql,/personalization_score/)
  assert.match(sql,/unnest\(v\.hobbies\)/)
  assert.match(discovery,/preferenceScore/)
  assert.match(discovery,/personalization\?\.hobbies/)
  assert.match(discovery,/activeType==='for_you'/)
})

test('personal account remains directly reachable from the public entry header',()=>{
  const header=read('components/BrandHeader.tsx')
  const dashboard=read('app/dashboard/page.tsx')
  assert.match(header,/href="\/dashboard" className="global-nav-link"/)
  assert.match(dashboard,/await requireUser\(\)/)
  assert.match(dashboard,/href="\/settings"[^>]*><b>Hesap ayarlarını aç/)
})
