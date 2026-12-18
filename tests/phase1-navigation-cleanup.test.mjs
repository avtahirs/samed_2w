import test from 'node:test'
import {readFileSync,existsSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('business actions live in one expandable account tree instead of duplicated button bars',()=>{
  const nav=read('components/RoleNav.tsx')
  const branch=read('components/BranchNavigator.tsx')
  const dashboard=read('app/dashboard/page.tsx')

  assert.match(nav,/href:'\/kesfet',label:'Keşfet'/)
  assert.match(nav,/href:'\/akis',label:'Akış'/)
  assert.match(nav,/href:'\/firsatlar',label:'Ticaret Merkezi'/)
  assert.match(nav,/href:'\/islemler',label:'İşlem Odaları'/)
  assert.match(nav,/href:'\/firma',label:'Şirket Merkezi'/)

  assert.match(branch,/branch-tree-group-button/)
  assert.doesNotMatch(branch,/Kartlar/)
  assert.doesNotMatch(branch,/branch-grid/)
  assert.doesNotMatch(dashboard,/action-hub-grid/)
  assert.doesNotMatch(dashboard,/hero-action-cluster/)
})

test('authenticated global header exposes only account discover and feed as primary user navigation',()=>{
  const header=read('components/BrandHeader.tsx')
  assert.doesNotMatch(header,/HeaderContextNav/)
  assert.doesNotMatch(header,/CockpitSwitch/)
  assert.match(header,/href="\/dashboard" className="global-nav-link"/)
  assert.match(header,/href="\/kesfet" className="global-nav-link"/)
  assert.match(header,/href="\/akis" className="global-nav-link"/)
  assert.doesNotMatch(header,/href="\/ucretlendirme"/)
  assert.match(header,/GlobalSearch/)
  assert.match(header,/LanguageSwitcher/)
  assert.match(header,/header-signout-form/)
})

test('legacy customer message route is removed after Connect migration',()=>{
  assert.equal(existsSync(new URL('../app/customer/messages/page.tsx',import.meta.url)),false)
})

test('Work header does not expose permission-blind duplicate publish action',()=>{
  const nav=read('components/WorkNav.tsx')
  assert.match(nav,/permissions\?\.can_publish/)
})

test('footer stays legal-only and does not repeat product navigation',()=>{
  const footer=read('components/BrandFooter.tsx')
  assert.match(footer,/footer\.privacy|t\(locale,'footer\.privacy'\)/)
  assert.match(footer,/footer\.terms|t\(locale,'footer\.terms'\)/)
  assert.doesNotMatch(footer,/>Keşfet</)
  assert.doesNotMatch(footer,/>Akış</)
  assert.doesNotMatch(footer,/>Work</)
})

test('platform management and Work navigation use their respective entry points',()=>{
  const header=read('components/BrandHeader.tsx')
  const dashboard=read('app/dashboard/page.tsx')
  const login=read('components/EmailOtpLogin.tsx')
  const management=read('app/admin/page.tsx')
  assert.doesNotMatch(header,/href="\/(?:admin|work)"/)
  assert.match(dashboard,/<b>WEONDU Work<\/b>/)
  assert.match(dashboard,/href="\/work"[^>]*><b>İş İlanlarını İncele/)
  assert.match(login,/entryMode==='admin'\?'\/admin':'\/dashboard'/)
  assert.match(management,/await requirePlatformAdmin\(\)/)
})
