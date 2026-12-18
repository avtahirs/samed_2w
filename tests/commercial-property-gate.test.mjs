import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('commercial property gate requires identity membership KYB and authority',()=>{
  const sql=read('supabase/migrations/064_commercial_property_identity_authority_gate.sql')
  assert.match(sql,/user_identity_checks/)
  assert.match(sql,/company_member_authority_checks/)
  assert.match(sql,/kyb_registration/)
  assert.match(sql,/signatory_authority/)
  assert.match(sql,/property_represent/)
  assert.match(sql,/property_sign/)
})

test('commercial property publish respond accept and Connect paths are protected',()=>{
  const sql=read('supabase/migrations/064_commercial_property_identity_authority_gate.sql')
  assert.match(sql,/assert_property_trade_gate\('publish'\)/)
  assert.match(sql,/assert_property_trade_gate\('respond'\)/)
  assert.match(sql,/assert_property_trade_gate\('accept'\)/)
  assert.match(sql,/assert_property_trade_gate\('connect'\)/)
  assert.match(sql,/trg_property_market_post_gate/)
  assert.match(sql,/trg_property_market_response_gate/)
  assert.match(sql,/trg_property_acceptance_gate/)
  assert.match(sql,/trg_property_connect_gate/)
})

test('acceptance requires user-level property signature authority in addition to representation',()=>{
  const sql=read('supabase/migrations/064_commercial_property_identity_authority_gate.sql')
  assert.match(sql,/if p_action='accept' and sign_value<>'clear'/)
  assert.match(sql,/ticari gayrimenkul imza yetkisi doğrulanmalı/)
})

test('identity records store verification outcome and references rather than raw identity document data',()=>{
  const sql=read('supabase/migrations/064_commercial_property_identity_authority_gate.sql')
  assert.match(sql,/source_provider/)
  assert.match(sql,/evidence_summary/)
  assert.match(sql,/source_reference/)
  assert.doesNotMatch(sql,/national_id_number|passport_number|identity_document_blob|tc_kimlik/)
})

test('admin can maintain identity and property authority verification records',()=>{
  const page=read('app/admin/uyum-risk/page.tsx')
  const actions=read('app/actions/core.ts')
  assert.match(page,/Kullanıcı Kimlik Doğrulaması/)
  assert.match(page,/Temsil \/ İmza Yetkisi/)
  assert.match(actions,/adminUpsertUserIdentityCheck/)
  assert.match(actions,/adminUpsertCompanyMemberAuthority/)
})

test('property UI blocks publication and trade actions until the gate is clear',()=>{
  const composer=read('components/OpportunityComposer.tsx')
  const newPage=read('app/firsatlar/yeni/page.tsx')
  const detail=read('app/firsatlar/[id]/page.tsx')
  assert.match(newPage,/property_trade_gate_snapshot/)
  assert.match(composer,/Ticari Gayrimenkul Doğrulama Kapısı/)
  assert.match(composer,/Doğrulamalar Tamamlanmalı/)
  assert.match(detail,/TİCARİ GAYRİMENKUL GÜVEN KAPISI/)
  assert.match(detail,/Ticari gayrimenkul yanıtı verilemez/)
  assert.match(detail,/propertyConnectGate/)
})
