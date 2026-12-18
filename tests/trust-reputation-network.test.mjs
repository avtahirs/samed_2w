import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('trust network migration separates verification from weighted endorsements',()=>{
  const sql=read('supabase/migrations/159_reputation_trust_network.sql')
  assert.match(sql,/create table if not exists public\.trust_endorsements/)
  assert.match(sql,/a company cannot endorse itself/)
  assert.match(sql,/a user cannot endorse themselves/)
  assert.match(sql,/then 0\.5/)
  assert.match(sql,/public_company_trust_profile/)
  assert.match(sql,/public_professional_trust_profile/)
  assert.match(sql,/coverage>=3/)
  assert.match(sql,/verified_profile boolean/)
})

test('company profile exposes verification bases trust dimensions and reputation network',()=>{
  const page=read('app/sirket/[id]/page.tsx')
  assert.match(page,/Doğrulanmış Şirket Profili/)
  assert.match(page,/VerificationBasis/)
  assert.match(page,/TrustScorePanel/)
  assert.match(page,/EndorsementNetwork/)
  assert.match(page,/Kimlik & Yetki/)
  assert.match(page,/İtibar Ağı/)
})

test('professional profile exposes verification bases trust dimensions and reputation network',()=>{
  const page=read('app/kullanici/[id]/page.tsx')
  assert.match(page,/rpc\('public_professional_trust_profile',\{p_user:id\}\)/)
  assert.match(page,/\{professional\?<\s*>\s*<section className="trust-profile-grid/)
  assert.match(page,/VerificationBasis/)
  assert.match(page,/TrustScorePanel/)
  assert.match(page,/EndorsementNetwork/)
  assert.match(page,/Yetkinlik Tasdikleri/)
  assert.match(page,/Görev Geçmişi/)
})

test('professional owner controls whether the public trust profile is visible',()=>{
  const profile=read('app/work/profile/edit/page.tsx')
  const actions=read('app/actions/trust.ts')
  assert.match(profile,/name="visibility"/)
  assert.match(profile,/WEONDU kullanıcıları/)
  assert.match(profile,/Herkese açık/)
  assert.match(actions,/set_professional_profile_visibility/)
  const owner=read('app/work/profile/page.tsx')
  assert.match(owner,/redirect\('\/kullanici\/'\+user\.id\)/)
})

test('trust profile UI states that endorsements do not replace verification',()=>{
  const component=read('components/TrustProfilePanel.tsx')
  assert.match(component,/Referanslar tek başına doğrulanmış statüsü oluşturmaz/)
  assert.match(component,/karşılıklı referansların etkisini sınırlar/)
  assert.match(component,/Ağırlık/)
})
