import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('WEONDU public IDs use K/C plus eight digits and protect the first 99',()=>{
  const migration=read('supabase/migrations/165_weondu_public_identity_registry.sql')
  assert.match(migration,/weondu_id ~ '\^\[KC\]\[0-9\]\{8\}\$'/)
  assert.match(migration,/v_num:=100\+floor\(random\(\)\*99999900\)/)
  assert.match(migration,/v_num not between 1 and 99/)
  assert.match(migration,/platform_owner\(\)/)
  assert.match(migration,/K00000001/)
  assert.match(migration,/K00000002/)
  assert.match(migration,/K00000003/)
})

test('W short names are case-insensitive and canonicalized with uppercase W prefix',()=>{
  const migration=read('supabase/migrations/165_weondu_public_identity_registry.sql')
  assert.match(migration,/regexp_replace\(v,'\^\[Ww\]:'/)
  assert.match(migration,/unique index if not exists weondu_identity_handle_unique[\s\S]*lower\(handle\)/)
  assert.match(migration,/'W:'\|\|lower\(r\.handle\)/)
})

test('new users and companies receive automatic identities through insert triggers',()=>{
  const migration=read('supabase/migrations/165_weondu_public_identity_registry.sql')
  assert.match(migration,/trg_weondu_profile_identity/)
  assert.match(migration,/trg_weondu_company_identity/)
  assert.match(migration,/ensure_weondu_identity\('user'/)
  assert.match(migration,/ensure_weondu_identity\('company'/)
})

test('reserved ID assignment is founder-only and exposed in owner center',()=>{
  const migration=read('supabase/migrations/165_weondu_public_identity_registry.sql')
  const action=read('app/actions/identity.ts')
  const ownerPage=read('app/admin/platform-sahibi/weondu-kimlikleri/page.tsx')
  assert.match(migration,/if not public\.platform_owner\(\) then raise exception 'platform owner access required'/)
  assert.match(action,/requirePlatformOwnerUnlocked/)
  assert.match(ownerPage,/K\/C 00000001–00000099/)
})

test('IDs and W short names appear on account, company and professional identity surfaces',()=>{
  const settings=read('app/settings/page.tsx')
  const company=read('app/sirket/[id]/page.tsx')
  const person=read('app/kullanici/[id]/page.tsx')
  assert.match(settings,/WEONDU KİMLİĞİ/)
  assert.match(settings,/W:/)
  assert.match(company,/WEONDU ID ·/)
  assert.match(person,/<span>\{identity\.weondu_handle\}<\/span>/)
  assert.match(person,/WEONDU ID · \{identity\.weondu_id\}/)
})

test('Discover resolves exact WEONDU IDs and W short names to public identity profiles',()=>{
  const discover=read('app/kesfet/page.tsx')
  assert.match(discover,/resolve_weondu_identity/)
  assert.match(discover,/\^\[KC\]\\d\{8\}\$/)
  assert.match(discover,/\^w:/)
  assert.match(discover,/redirect\('\/sirket\/'/)
  assert.match(discover,/if\(hit\?\.entity_type==='user'\)redirect\('\/kullanici\/'\+hit\.entity_id\)/)
})


test('public W identity respects account privacy and uses a generic user profile route',()=>{
  const migration=read('supabase/migrations/167_public_weondu_user_identity_profile.sql')
  const profile=read('app/kullanici/[id]/page.tsx')
  const discover=read('app/kesfet/page.tsx')
  assert.match(migration,/public_identity_mode in \('full','alias'\)/)
  assert.match(migration,/when p\.public_identity_mode='alias' then 'WEONDU kullanıcısı'/)
  assert.match(profile,/rpc\('public_user_identity_profile',\{p_user:id\}\)/)
  assert.match(profile,/if\(!identity\|\|!profile\)notFound\(\)/)
  assert.match(profile,/\{identity\.weondu_handle\}/)
  assert.match(discover,/redirect\('\/kullanici\/'/)
})

test('deleted accounts retire their WEONDU IDs instead of recycling them',()=>{
  const migration=read('supabase/migrations/168_retire_deleted_weondu_ids.sql')
  const registry=read('supabase/migrations/165_weondu_public_identity_registry.sql')
  assert.match(migration,/trg_retire_weondu_user_identity/)
  assert.match(migration,/trg_retire_weondu_company_identity/)
  assert.match(migration,/weondu_retired_ids/)
  assert.match(registry,/not exists\(select 1 from public\.weondu_retired_ids/)
})
