import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync,existsSync} from 'node:fs'
const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('multi-account identity surface is wired to account navigation and private identity RPCs',()=>{
  assert.equal(existsSync(new URL('../app/hesaplarim/page.tsx',import.meta.url)),true)
  const panel=read('components/AccountNetworkPanel.tsx')
  const action=read('app/actions/account-identity.ts')
  const header=read('components/BrandHeader.tsx')
  assert.match(panel,/my_account_network/)
  assert.match(panel,/my_account_roles/)
  assert.match(panel,/my_account_capabilities/)
  assert.match(panel,/Takma isim/)
  assert.match(panel,/kişi başına tek hesap şartı yoktur/)
  assert.match(panel,/başka bir hesaba otomatik aktarılmaz/)
  assert.match(action,/set_account_identity_mode/)
  const migration=read('supabase/migrations/162_independent_account_identity_policy.sql')
  assert.match(migration,/select 'account:'\|\|p_user::text/)
  assert.match(migration,/Returns only the current WEONDU account/)
  const verificationMigration=read('supabase/migrations/163_independent_account_verification_policy.sql')
  assert.match(verificationMigration,/same person reference may exist on multiple accounts/)
  assert.doesNotMatch(verificationMigration,/person already has a WEONDU account/)
  assert.match(header,/href="\/hesaplarim"/)
})
