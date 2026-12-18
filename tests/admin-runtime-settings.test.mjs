import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('runtime settings support open invite-only and closed registration modes',()=>{
  const sql=read('supabase/migrations/071_admin_runtime_settings.sql')
  assert.match(sql,/registration_mode in \('open','invite_only','closed'\)/)
  assert.match(sql,/public_runtime_settings/)
  assert.match(sql,/admin_update_runtime_settings/)
  assert.match(sql,/valid pilot invitation required/)
})

test('invite-only registration is enforced in both application and database layers',()=>{
  const sql=read('supabase/migrations/071_admin_runtime_settings.sql')
  const auth=read('app/actions/auth.ts')
  assert.match(sql,/mode_value='invite_only'/)
  assert.match(sql,/used_count=used_count\+1/)
  assert.match(auth,/registration_mode==='invite_only'/)
  assert.match(auth,/pilot_invite_available/)
  assert.match(auth,/invite_code:inviteCode/)
})

test('signup page reflects the admin-controlled registration state',()=>{
  const page=read('app/auth/signup/page.tsx')
  assert.match(page,/public_runtime_settings/)
  assert.match(page,/Yeni hesap kaydı şu anda kapalı/)
  assert.match(page,/Davet kodu/)
  assert.match(page,/WEONDU Yönetim Notu/)
})

test('platform owner system settings page and navigation are available',()=>{
  const page=read('app/admin/sistem-ayarlari/page.tsx')
  const nav=read('components/RoleNav.tsx')
  const center=read('app/admin/page.tsx')
  assert.match(page,/Yeni Hesap Açma Politikası/)
  assert.match(page,/adminUpdateRuntimeSettings/)
  assert.match(nav,/href:'\/admin\/sistem-ayarlari',label:'Sistem Ayarları'/)
  assert.match(page,/requirePlatformOwnerUnlocked/)
  assert.match(nav,/label:'Sistem Ayarları'/)
})

test('email-link login can target the unified management center',()=>{
  const login=read('components/EmailOtpLogin.tsx')
  const security=read('lib/security.ts')
  assert.match(login,/entryMode==='admin'\?'\/admin':'\/dashboard'/)
  assert.match(login,/emailRedirectTo/)
  assert.match(security,/value==='\/admin'/)
})


test('pilot invites are admin-readable and can be explicitly disabled or re-enabled',()=>{
  const sql=read('supabase/migrations/072_pilot_invite_admin_control.sql')
  const page=read('app/admin/sistem-ayarlari/page.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(sql,/pilot_invites_admin_read/)
  assert.match(sql,/admin_set_pilot_invite_active/)
  assert.match(page,/Kapat/)
  assert.match(page,/Yeniden Aç/)
  assert.match(actions,/admin_set_pilot_invite_active/)
})


test('pilot invite RLS keeps admin read access without overlapping deny policy',()=>{
  const sql=read('supabase/migrations/073_pilot_invite_policy_cleanup.sql')
  assert.match(sql,/drop policy if exists pilot_invites_no_direct_access/)
  assert.match(sql,/revoke insert,update,delete,truncate,references,trigger/)
})
