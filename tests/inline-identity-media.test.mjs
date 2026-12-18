import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('inline identity component always renders image before the displayed name',()=>{
  const component=read('components/IdentityName.tsx')
  const avatar=component.indexOf('identity-name-avatar')
  const name=component.indexOf('identity-name-text')
  assert.ok(avatar>=0)
  assert.ok(name>avatar)
})

test('core social and transaction surfaces use inline identity imagery',()=>{
  const paths=[
    'app/akis/page.tsx',
    'app/akis/[id]/page.tsx',
    'app/connect/page.tsx',
    'app/connect/[id]/page.tsx',
    'app/islemler/[id]/page.tsx',
    'app/firsatlar/[id]/page.tsx',
    'app/work/jobs/[id]/page.tsx',
    'app/admin/mesajlar/[id]/page.tsx',
    'app/dashboard/page.tsx',
    'components/TrustProfilePanel.tsx'
  ]
  for(const path of paths){
    const source=read(path)
    assert.match(source,/IdentityName(?:Server)?/)
  }
})

test('the account center renders user photos and company logos in acting context choices',()=>{
  const accountCenter=read('app/dashboard/page.tsx')
  assert.match(accountCenter,/rpc\('public_identity_media',\{p_target_type:'user',p_target:user\.id\}\)/)
  assert.match(accountCenter,/rpc\('public_identity_media_batch',\{p_user_ids:\[\],p_company_ids:companyIds\}\)/)
  assert.match(accountCenter,/<IdentityName[^>]*imageUrl=\{imageUrl\} kind="person"/)
  assert.match(accountCenter,/<IdentityName[^>]*imageUrl=\{companyMedia\.get\(ctx\.company_id\)\} kind="company"/)
})

test('identity images use a circular compact avatar shell',()=>{
  const css=read('app/globals.css')
  assert.match(css,/\.identity-name-avatar\{/)
  assert.match(css,/border-radius:50%/)
})
