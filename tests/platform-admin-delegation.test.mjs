import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('platform admin delegation defines operational permissions separately from owner-only secrets',()=>{
  const lib=read('lib/platform-admin.ts')
  for(const permission of [
    'dashboard.view','approvals.view','approvals.manage','users.view','users.manage',
    'compliance.view','compliance.manage','messages.view','messages.reply','trade.view','trade.manage'
  ])assert.match(lib,new RegExp(permission.replace('.','\\.')))
  assert.match(lib,/DELEGABLE_PLATFORM_ADMIN_PERMISSIONS/)
  assert.doesNotMatch(lib,/DELEGABLE_PLATFORM_ADMIN_PERMISSIONS=[\s\S]*'billing\.manage'/)
  assert.doesNotMatch(lib,/DELEGABLE_PLATFORM_ADMIN_PERMISSIONS=[\s\S]*'audit\.view'/)
})

test('only platform owner can assign delegated management access',()=>{
  const sql=read('supabase/migrations/079_platform_admin_delegation.sql')
  const action=read('app/actions/admin-access.ts')
  assert.match(sql,/owner_set_platform_admin_access/)
  assert.match(sql,/owner accounts are not delegated accounts/)
  assert.match(sql,/platform_admin_access_updated/)
  assert.match(action,/requirePlatformOwnerUnlocked/)
  assert.match(action,/p_permissions:permissions/)
})

test('delegated access is time limited and active-user bound',()=>{
  const sql=read('supabase/migrations/079_platform_admin_delegation.sql')
  assert.match(sql,/expires_at/)
  assert.match(sql,/join public\.profiles p on p\.id=m\.user_id and p\.is_active/)
})

test('admin navigation shows only granted operational areas and owner-only tree for owner',()=>{
  const nav=read('components/RoleNav.tsx')
  assert.match(nav,/can\('approvals\.view'\)/)
  assert.match(nav,/can\('users\.view'\)/)
  assert.match(nav,/can\('messages\.view'\)/)
  assert.match(nav,/can\('trade\.view'\)/)
  assert.match(nav,/isOwner.*Platform Sahibi/s)
  assert.match(nav,/isOwner.*Yetki Yönetimi/s)
})

test('owner has checkbox based access management panel',()=>{
  const page=read('app/admin/yetkiler/page.tsx')
  assert.match(page,/WEONDU ADMIN · YETKİ YÖNETİMİ/)
  assert.match(page,/type="checkbox" name="permissions"/)
  assert.match(page,/Yetki bitiş tarihi/)
  assert.match(page,/requirePlatformOwnerUnlocked/)
})

test('delegated operations use database and action-layer authorization',()=>{
  const sql=read('supabase/migrations/080_delegated_operations_access.sql')
  const core=read('app/actions/core.ts')
  assert.match(sql,/operations\.manage/)
  assert.match(sql,/messages_platform_operations_insert/)
  assert.match(core,/requireRoleOrPlatformPermission/)
  assert.match(core,/operations\.manage/)
})

test('financial reports are owner-only in the current confidentiality model',()=>{
  const page=read('app/admin/raporlar/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(page,/requirePlatformOwnerUnlocked/)
  assert.match(nav,/isOwner.*Finansal Raporlar & Gelir/s)
})

test('platform ownership is explicit and independent from business role',()=>{
  const sql=read('supabase/migrations/086_explicit_platform_owner_registry.sql')
  assert.match(sql,/create table if not exists public\.platform_owners/)
  assert.match(sql,/from public\.platform_owners o/)
  assert.doesNotMatch(sql,/where p\.id=auth\.uid\(\) and p\.role='admin'/)
})

test('email-link login can target management and management access is checked server-side',()=>{
  const login=read('components/EmailOtpLogin.tsx')
  const lib=read('lib/platform-admin.ts')
  assert.match(login,/entryMode==='admin'\?'\/admin':'\/dashboard'/)
  assert.match(login,/emailRedirectTo/)
  assert.match(lib,/current_platform_admin_access/)
  assert.match(lib,/if\(!access\.isOwner&&!access\.isDelegate\)redirect\('\/dashboard'\)/)
})

test('management message links follow platform access rather than legacy profile role',()=>{
  const header=read('components/BrandHeader.tsx')
  assert.match(header,/rpc\('current_platform_admin_access'\)/)
  assert.match(header,/const permissions=\(access\?\.permissions\|\|\[\]\) as string\[\]/)
  assert.match(header,/canManageMessages=!!access\?\.is_owner\|\|\(\s*!!access\?\.is_delegate&&\(permissions\.includes\('\*'\)\|\|permissions\.includes\('messages\.view'\)\)\s*\)/)
  assert.match(header,/messageHref=canManageMessages\?'\/admin\/mesajlar':'\/admin-mesajlari'/)
})
