import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('profile media migration adds photo/logo columns and a restricted image bucket',()=>{
  const migration=read('supabase/migrations/169_profile_photo_company_logo.sql')
  assert.match(migration,/profile_image_path/)
  assert.match(migration,/logo_path/)
  assert.match(migration,/profile-media/)
  assert.match(migration,/5242880/)
  assert.match(migration,/image\/jpeg/)
  assert.match(migration,/image\/png/)
  assert.match(migration,/image\/webp/)
  assert.match(migration,/storage\.foldername\(name\).*auth\.uid/s)
})

test('profile media changes are server-authorized and company logos require company settings authority',()=>{
  const migration=read('supabase/migrations/169_profile_photo_company_logo.sql')
  const action=read('app/actions/identity.ts')
  assert.match(migration,/current_company_has_permission\('company\.settings_manage'\)/)
  assert.match(migration,/company_member_is_base_admin/)
  assert.match(migration,/storage\.objects/)
  assert.match(action,/set_my_identity_image/)
})

test('personal profiles and company profiles expose image controls',()=>{
  const settings=read('app/settings/page.tsx')
  const professionalEdit=read('app/work/profile/edit/page.tsx')
  const companyCenter=read('app/firma/page.tsx')
  assert.match(settings,/IdentityImagePicker kind="person"/)
  assert.match(professionalEdit,/IdentityImagePicker kind="person"/)
  assert.match(companyCenter,/IdentityImagePicker kind="company"/)
})

test('public person and company profiles render saved imagery',()=>{
  const company=read('app/sirket/[id]/page.tsx')
  const person=read('app/kullanici/[id]/page.tsx')
  assert.match(company,/public_identity_media/)
  assert.match(company,/company-logo/)
  assert.match(person,/rpc\('public_identity_media',\{p_target_type:'user',p_target:id\}\)/)
  assert.match(person,/<IdentityName name=\{displayName\} imageUrl=\{photoUrl\} kind="person"/)
})
