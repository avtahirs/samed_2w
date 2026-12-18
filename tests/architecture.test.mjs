import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('WEONDU public entry keeps only account discover and feed in the primary header',()=>{
  const header=read('components/BrandHeader.tsx')
  const roleNav=read('components/RoleNav.tsx')
  assert.match(header,/href="\/dashboard" className="global-nav-link"/)
  assert.match(header,/href="\/kesfet" className="global-nav-link"/)
  assert.match(header,/href="\/akis" className="global-nav-link"/)
  assert.doesNotMatch(header,/href="\/firsatlar" className="global-nav-link"/)
  assert.doesNotMatch(header,/href="\/islemler" className="global-nav-link"/)
  assert.match(roleNav,/href:'\/firsatlar',label:'Ticaret Merkezi'/)
  assert.match(roleNav,/href:'\/islemler',label:'İşlem Odaları'/)
})

test('Discover remains finding and evaluation, not content or trade creation',()=>{
  const discover=read('components/DiscoveryFeed.tsx')
  assert.doesNotMatch(discover,/discover-demand-btn/)
  assert.doesNotMatch(discover,/\/akis\/yeni/)
  assert.doesNotMatch(discover,/discover-bottom-nav/)
  assert.match(discover,/\['offers','◇','Sunumlar'\]/)
})

test('Trade owns pre-acceptance offer and decision functions',()=>{
  const trade=read('app/firsatlar/page.tsx')
  assert.match(trade,/TİCARET <span>MERKEZİ<\/span>/)
  assert.match(trade,/href="\/firsatlar\/tedarik">Tedarik Projeleri/)
  assert.match(trade,/href="\/teklifler">Tekliflerim/)
  assert.match(trade,/Teklif \/ BAFO → Kabul → İşlem/)
  assert.match(trade,/Teknik Bakım/)
  assert.match(trade,/Kiralama/)
  assert.match(trade,/Devir & Tasfiye/)
  assert.doesNotMatch(trade,/\/provider\/jobs|\/customer\/requests|\/provider\/rentals|href=\"\/devir\"/)
})

test('Operations lists only accepted transaction rooms',()=>{
  const operations=read('app/islemler/page.tsx')
  const dashboard=read('app/dashboard/page.tsx')
  const company=read('app/firma/page.tsx')
  assert.match(operations,/from\('transaction_rooms'\)/)
  assert.doesNotMatch(operations,/from\('core_operations'\)/)
  assert.match(operations,/await requireCompanyUser\(\)/)
  assert.match(operations,/\.or\('owner_company_id\.eq\.'\+companyId\+',counterparty_company_id\.eq\.'\+companyId\)/)
  assert.match(operations,/Kabul Sonrası İşlemler/)
  assert.match(company,/href="\/islemler"[^>]*><b>İşlem Odaları/)
  assert.doesNotMatch(dashboard,/from\('transaction_rooms'\)/)
})
