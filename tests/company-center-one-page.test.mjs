import test from 'node:test'
import {readFileSync,existsSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('business navigation exposes one Company entry instead of separate corporate management pages',()=>{
  const nav=read('components/RoleNav.tsx')
  assert.match(nav,/href:'\/firma',label:'Şirket Merkezi'/)
  assert.doesNotMatch(nav,/label:'Kabiliyet Pasaportu'/)
  assert.doesNotMatch(nav,/label:'Ekip & Yetkiler'/)
  assert.doesNotMatch(nav,/label:'İşlem Politikaları'/)
  assert.doesNotMatch(nav,/label:'Yetki Limitleri'/)
  assert.doesNotMatch(nav,/label:'Ayarlar'/)
})

test('unified Company center contains corporate profile capability compliance team policies and authority limits',()=>{
  const page=read('app/firma/page.tsx')
  assert.match(page,/await requireCompanyUser\(\)/)
  assert.match(page,/aria-label="Şirket hesabı bölümleri"/)
  for(const [id,label] of [
    ['bilgiler','Şirket Profili & Kimlik'],
    ['kabiliyet','Kabiliyet Pasaportu'],
    ['dogrulama','Doğrulama & Güven'],
    ['ekip','Ekip & Yetkiler'],
    ['politikalar','İşlem Politikaları'],
    ['yetki-limitleri','Yetki / Harcama Limitleri']
  ]){
    assert.match(page,new RegExp('<details[^>]*id="section-'+id+'">\\s*<summary><span>\\d+</span><div><b>'+label+'</b>'),label)
    assert.match(page,new RegExp('<section id="'+id+'" className="company-center-section">'),id)
  }
})

test('legacy company management routes are removed after unified Company center migration',()=>{
  const removed=[
    'app/customer/company/page.tsx',
    'app/kabiliyet/page.tsx',
    'app/firma/ekip-yetkiler/page.tsx',
    'app/firma/islem-politikalari/page.tsx',
    'app/firma/yetki-limitleri/page.tsx'
  ]
  for(const path of removed)assert.equal(existsSync(new URL('../'+path,import.meta.url)),false,path)
})

test('personal account settings remain available from the single WEONDU account',()=>{
  const page=read('app/settings/page.tsx')
  const account=read('app/dashboard/page.tsx')
  assert.doesNotMatch(page,/redirect\('\/firma#bilgiler'\)/)
  assert.match(page,/await requireUser\(\)/)
  assert.match(page,/href="\/dashboard">← Hesabıma Dön/)
  assert.match(account,/href="\/settings"[^>]*><b>Hesap ayarlarını aç/)
  assert.match(page,/Hesap Ayarları/)
})

test('corporate actions refresh the unified Company center',()=>{
  for(const path of [
    'app/actions/company-team.ts',
    'app/actions/company-policies.ts',
    'app/actions/company-authority.ts'
  ]) assert.match(read(path),/revalidatePath\('\/firma'\)/,path)
  const core=read('app/actions/core.ts')
  assert.match(core,/revalidatePath\('\/firma'\)/)
})

test('Company center has sticky internal navigation rather than separate-page navigation',()=>{
  const css=read('app/globals.css')
  assert.match(css,/\.company-center-tree-nav\{/)
  assert.match(css,/position:sticky/)
  assert.match(css,/\.company-center-section\{/)
  assert.match(css,/scroll-margin-top/)
})
