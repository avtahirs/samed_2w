import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('authenticated users switch between their personal account and company acting contexts',()=>{
  const dashboard=read('app/dashboard/page.tsx')
  const company=read('app/firma/page.tsx')
  const action=read('app/actions/context.ts')
  const migration=read('supabase/migrations/157_acting_context.sql')

  assert.match(dashboard,/await requireUser\(\)/)
  assert.match(dashboard,/rpc\('my_acting_contexts'\)/)
  assert.match(dashboard,/filter\(x=>x\.context_type==='company'\)/)
  assert.match(dashboard,/<form action=\{setActingContext\}[\s\S]*name="company_id" value=\{ctx\.company_id\}/)
  assert.match(action,/await requireUser\(\)/)
  assert.match(action,/rpc\('set_active_context',\{p_company:companyId\}\)/)
  assert.match(company,/<IdentityNameServer[^>]*entityType="company" entityId=\{companyId\}/)
  assert.match(company,/href="\/dashboard">Kişisel Hesabıma Dön/)
  assert.match(migration,/active_company_id uuid references public\.companies/)
  assert.match(migration,/create or replace function public\.set_active_context/)
  assert.match(migration,/active_context_changed/)
})

test('company-only application access is bound to the active company context',()=>{
  const auth=read('lib/auth.ts')
  const company=read('app/firma/page.tsx')
  assert.match(auth,/rpc\('current_company_id'\)/)
  assert.match(auth,/if \(!companyId\) redirect\('\/dashboard\?context=personal'\)/)
  assert.match(auth,/\.eq\('user_id',ctx\.user\.id\)\s*\.eq\('company_id',companyId\)/)
  assert.match(auth,/if \(!member\) redirect\('\/dashboard\?context=personal'\)/)
  assert.match(company,/href="\/firsatlar"/)
  assert.match(company,/href="\/islemler"/)
  for(const path of ['app/firsatlar/page.tsx','app/islemler/page.tsx']){
    assert.match(read(path),/await requireCompanyUser\(\)/,path)
  }
})

test('company representatives must have their own WEONDU user account',()=>{
  const signup=read('app/auth/signup/page.tsx')
  const auth=read('app/actions/auth.ts')
  const matrix=read('supabase/migrations/052_company_role_permission_matrix.sql')
  const unified=read('supabase/migrations/097_unified_account_company_invites.sql')

  assert.match(signup,/name="full_name"[^>]*required/)
  assert.match(auth,/full_name = z\.string\(\)\.min\(2\)/)
  assert.match(matrix,/active WEONDU account not found/)
  assert.match(matrix,/target_user_id uuid not null references public\.profiles\(id\)/)
  assert.match(unified,/i\.target_user_id<>auth\.uid\(\)/)
})


test('completed onboarding exposes clear company navigation',()=>{
  const onboarding=read('app/onboarding/page.tsx')
  assert.match(onboarding,/href="\/firma">Şirket Merkezine Git/)
  assert.match(onboarding,/href=\{'\/sirket\/'\+companyId\}>Şirket Profilini Gör/)
  assert.match(onboarding,/href="\/dashboard">Ana Panele Dön/)
})

test('the company account separates management from the public company profile',()=>{
  const dashboard=read('app/dashboard/page.tsx')
  const company=read('app/firma/page.tsx')
  assert.match(dashboard,/name="return_to" value="\/firma"/)
  assert.match(company,/await requireCompanyUser\(\)/)
  assert.match(company,/href=\{'\/sirket\/'\+companyId\}>Dışarıdan Görünen Şirket Profili/)
  assert.match(read('app/sirket/[id]/page.tsx'),/public_identity_media/)
})
