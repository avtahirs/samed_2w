import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('company transaction policies define deterministic matching controls',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  for(const token of [
    'company_transaction_policies','transaction_policy_applications',
    'amount_min','amount_currency','high_value_only','new_counterparty_only',
    'hs_prefix','country_match','required_compliance_checks',
    'require_trust_clear','require_shared_document'
  ]) assert.match(sql,new RegExp(token))
})

test('policy revision is frozen once a policy is applied to a transaction',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  assert.match(sql,/unique\(operation_id,company_id,policy_id\)/)
  assert.match(sql,/on conflict\(operation_id,company_id,policy_id\) do nothing/)
  assert.match(sql,/policy_revision/)
  assert.doesNotMatch(sql,/on conflict\(operation_id,company_id,policy_id,policy_revision\)/)
})

test('new transactions receive policies automatically while existing transactions require explicit rescan',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  const page=read('app/islemler/[id]/page.tsx')
  assert.match(sql,/trg_apply_transaction_policies_after_milestones/)
  assert.match(sql,/sync_my_transaction_policies/)
  assert.match(page,/Politikaları Yeniden Tara/)
})

test('policy gates combine approval compliance trust and document requirements',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  assert.match(sql,/transaction_policy_gate_snapshot/)
  assert.match(sql,/Yönetici onayı tamamlanmadı/)
  assert.match(sql,/Bütçe sahibi onayı tamamlanmadı/)
  assert.match(sql,/Hukuk \/ uyum onayı tamamlanmadı/)
  assert.match(sql,/Nihai şirket onayı tamamlanmadı/)
  assert.match(sql,/company_compliance_status/)
  assert.match(sql,/transaction_trust_snapshot/)
  assert.match(sql,/policy_document/)
  assert.match(sql,/company transaction policy requirements are not satisfied/)
})

test('counterparty cannot inspect private company policy gate state',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  assert.match(sql,/p_company<>public\.current_company_id\(\)/)
  assert.match(sql,/company_transaction_policies_read/)
  assert.match(sql,/approval\.policy_manage/)
})

test('active policy assignees cannot lose authority before policy reassignment',()=>{
  const sql=read('supabase/migrations/053_corporate_transaction_policy_engine.sql')
  assert.match(sql,/assert_policy_assignee_change_allowed/)
  assert.match(sql,/reassign the policy first/)
  assert.match(sql,/set_company_member_function_roles/)
  assert.match(sql,/set_company_member_admin/)
  assert.match(sql,/member is assigned to an active transaction policy/)
})

test('policy management and transaction room UIs expose applied controls',()=>{
  const page=read('app/firma/page.tsx')
  const room=read('app/islemler/[id]/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(page,/İşlem Politikaları/)
  assert.match(page,/Koşul → Kontrol → Kapı/)
  assert.match(page,/Politikayı Oluştur/)
  assert.match(page,/Daha önce işleme uygulanmış revizyonlar korunur/)
  assert.match(room,/Bu İşleme Uygulanan Kurallar/)
  assert.match(room,/KONTROL BEKLİYOR/)
  assert.match(nav,/href:'\/firma',label:'Şirket Merkezi'/)
})
