import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('pricing constants preserve the approved hybrid model',()=>{
  const pricing=read('lib/pricing.ts')
  assert.match(pricing,/monthlyUsd:29/)
  assert.match(pricing,/yearlyUsd:290/)
  assert.match(pricing,/monthlyUsd:299/)
  assert.match(pricing,/yearlyUsd:2990/)
  assert.match(pricing,/listValueUsd:1/)
  assert.match(pricing,/includedUsers:2/)
  assert.match(pricing,/includedUsers:4/)
  assert.match(pricing,/Kasım sonuna kadar ücretsiz/)
})

test('pricing page explains credit and exclusions without activating checkout',()=>{
  const page=read('app/ucretlendirme/page.tsx')
  assert.match(page,/PRICING\.buyerPersonal\.name/)
  assert.match(page,/PRICING\.businessAccess\.name/)
  assert.match(page,/PRICING\.unlimitedDigital\.name/)
  assert.match(page,/PRICING\.credit\.label/)
  assert.match(page,/2 kullanıcı için|businessUsers\} kullanıcı için/)
  assert.match(page,/4 kullanıcı için|unlimitedUsers\} kullanıcı için/)
  assert.match(page,/API çağrısı başına gizli ücret yok/)
  assert.match(page,/Escrow\/emanet/)
  assert.match(page,/Faz 1'de WEONDU ödeme tahsil etmez/)
  assert.doesNotMatch(page,/checkout|Satın Al|Ödeme Yap/)
})

test('signed-in users reach pricing through the account center',()=>{
  const header=read('components/BrandHeader.tsx')
  const accountCenter=read('app/dashboard/page.tsx')
  assert.match(header,/\{user\s*\?<Link href="\/dashboard"[^>]*>[^<]*Hesabım/)
  assert.doesNotMatch(header,/href="\/ucretlendirme"/)
  assert.match(accountCenter,/await requireUser\(\)/)
  assert.match(accountCenter,/<Link href="\/ucretlendirme"[^>]*><b>Ücretlendirme<\/b>/)
})
