import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('read-only admin pages hide mutating controls behind manage permissions',()=>{
  const cases=read('app/admin/cases/page.tsx')
  const verify=read('app/admin/dogrulama/page.tsx')
  const opportunities=read('app/admin/firsatlar/page.tsx')
  const billing=read('app/admin/ucretlendirme/page.tsx')
  const compliance=read('app/admin/uyum-risk/page.tsx')

  assert.match(cases,/canManage&&<ActionForm className="form" action=\{adminResolveTransactionCase\}/)
  assert.match(verify,/canManage&&<ActionForm className="form" action=\{adminUpsertCategoryVerification\}/)
  assert.match(opportunities,/canManage&&\['active','suspended'\]\.includes/)
  assert.match(billing,/canManage&&<ActionForm className="form" action=\{adminSetBillingMode\}/)
  assert.match(compliance,/canManage&&<ActionForm className="form" action=\{adminUpsertUserIdentityCheck\}/)
})

test('delegated operational actions remain permission gated while owner-only areas stay owner-only',()=>{
  const system=read('app/admin/sistem-ayarlari/page.tsx')
  const messages=read('app/admin/mesajlar/[id]/page.tsx')
  const reports=read('app/admin/raporlar/page.tsx')

  assert.match(system,/requirePlatformOwnerUnlocked/)
  assert.match(messages,/canManage=can\('messages\.reply'\)/)
  assert.match(messages,/canManage&&<ActionForm className="form admin-message-reply"/)
  assert.match(reports,/requirePlatformOwnerUnlocked/)
})


test('platform management navigation is hidden without real platform access',()=>{
  const header=read('components/BrandHeader.tsx')
  const roleNav=read('components/RoleNav.tsx')
  assert.doesNotMatch(header,/href="\/admin"/)
  assert.match(roleNav,/rpc\('current_platform_admin_access'\)/)
  assert.match(roleNav,/const isOwner=!!access\.is_owner/)
  assert.match(roleNav,/const isDelegate=!!access\.is_delegate/)
  assert.match(roleNav,/if\(!isOwner&&!isDelegate\)return null/)
  assert.match(roleNav,/can\('dashboard\.view'\)\?\[\{href:'\/admin'/)
})

test('platform admin routes require platform access or owner access',()=>{
  const guarded=[
    ['app/admin/page.tsx',/requirePlatformAdmin\(/],
    ['app/admin/users/page.tsx',/requirePlatformAdmin\('users\.view'\)/],
    ['app/admin/dogrulama/page.tsx',/requirePlatformAdmin\('compliance\.view'\)/],
    ['app/admin/uyum-risk/page.tsx',/requirePlatformAdmin\('compliance\.view'\)/],
    ['app/admin/firsatlar/page.tsx',/requirePlatformAdmin\('trade\.view'\)/],
    ['app/admin/kuyruk/page.tsx',/requirePlatformAdmin\('queue\.view'\)/],
    ['app/admin/mesajlar/page.tsx',/requirePlatformAdmin\('messages\.view'\)/],
    ['app/admin/platform-sahibi/page.tsx',/requirePlatformOwner\(/],
    ['app/admin/finance/page.tsx',/^import \{redirect\} from 'next\/navigation'\s*export default function FinanceLegacyRedirect\(\)\{\s*redirect\('\/admin\/raporlar'\)\s*\}\s*$/],
    ['app/admin/raporlar/page.tsx',/requirePlatformOwnerUnlocked\(/],
    ['app/admin/ucretlendirme/page.tsx',/requirePlatformOwnerUnlocked\(/],
    ['app/admin/sistem-ayarlari/page.tsx',/requirePlatformOwnerUnlocked\(/],
    ['app/admin/yetkiler/page.tsx',/requirePlatformOwnerUnlocked\(/]
  ]
  for(const [file,guard] of guarded){
    assert.match(read(file),guard,file+' must stay platform-access gated')
  }
})
