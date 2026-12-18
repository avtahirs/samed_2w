import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('admin management center is the primary system control surface',()=>{
  const page=read('app/admin/page.tsx')
  assert.match(page,/WEONDU ADMIN · YÖNETİM KOKPİTİ/)
  assert.match(page,/WEONDU'yu buradan yönetin/)
  assert.match(page,/Kullanıcı Yönetimi/)
  assert.match(page,/Uyum, Kimlik & Yetki/)
  assert.match(page,/Uyuşmazlık & Garanti/)
  assert.match(page,/Platform Sahibi Merkezi/)
})

test('admin management center exposes operational KPIs and pending controls',()=>{
  const page=read('app/admin/page.tsx')
  assert.match(page,/activeUsers/)
  assert.match(page,/activeCompanies/)
  assert.match(page,/activeMarket/)
  assert.match(page,/openTransactions/)
  assert.match(page,/identityAttention/)
  assert.match(page,/complianceAttention/)
  assert.match(page,/authorityAttention/)
  assert.match(page,/openCases/)
})

test('management login and permission-gated navigation lead to the management center',()=>{
  const nav=read('components/RoleNav.tsx')
  const login=read('components/EmailOtpLogin.tsx')
  assert.match(login,/entryMode==='admin'\?'\/admin':'\/dashboard'/)
  assert.match(nav,/can\('dashboard\.view'\)\?\[\{href:'\/admin',label:'Yönetim Merkezi'/)
})

test('admin center remains platform-permission protected',()=>{
  const page=read('app/admin/page.tsx')
  assert.match(page,/requirePlatformAdmin\(\)/)
})


test('approval center unifies identity compliance authority category and dispute queues',()=>{
  const page=read('app/admin/onay-merkezi/page.tsx')
  assert.match(page,/WEONDU ADMIN · ONAY MERKEZİ/)
  assert.match(page,/Kimlik İncelemeleri/)
  assert.match(page,/Şirket Kontrolleri/)
  assert.match(page,/Yetki Kontrolleri/)
  assert.match(page,/Kategori Doğrulamaları/)
  assert.match(page,/Açık Dosyalar/)
})

test('expired verification records require renewal instead of one-click approval',()=>{
  const page=read('app/admin/onay-merkezi/page.tsx')
  assert.match(page,/Yenile \/ İncele/)
  assert.match(page,/x\.status==='review'/)
  assert.match(page,/x\.status==='pending'/)
})

test('admin management center routes pending work to approval center',()=>{
  const page=read('app/admin/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(page,/href="\/admin\/onay-merkezi">Bekleyenleri İncele/)
  assert.match(page,/title:'Onay Merkezi'/)
  assert.match(nav,/href:'\/admin\/onay-merkezi',label:'Onay Merkezi'/)
})


test('management surfaces expose direct WEONDU Business switch',()=>{
  const page=read('app/admin/page.tsx')
  const owner=read('app/admin/platform-sahibi/page.tsx')
  assert.match(page,/WEONDU Business’a Geç/)
  assert.match(owner,/WEONDU Business’a Geç/)
  assert.match(page,/href="\/kesfet"/)
  assert.match(owner,/href="\/kesfet"/)
})
