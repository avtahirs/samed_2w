import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('company functional roles and granular permissions are modeled separately from base membership',()=>{
  const sql=read('supabase/migrations/052_company_role_permission_matrix.sql')
  assert.match(sql,/company_function_roles/)
  assert.match(sql,/company_permissions/)
  assert.match(sql,/company_member_function_roles/)
  assert.match(sql,/member_role/)
  for(const role of ['manager','procurement','budget_owner','legal_compliance','finance','operations','final_authority']){
    assert.match(sql,new RegExp("'"+role+"'"))
  }
})

test('base admins have implicit permissions while regular members inherit only functional role permissions',()=>{
  const sql=read('supabase/migrations/052_company_role_permission_matrix.sql')
  assert.match(sql,/company_member_is_base_admin/)
  assert.match(sql,/company_user_has_permission/)
  assert.match(sql,/company_admin','provider_admin/)
  assert.match(sql,/company_function_role_permissions/)
  assert.match(sql,/current_company_has_permission/)
})

test('company membership uses invitation and explicit user acceptance',()=>{
  const sql=read('supabase/migrations/052_company_role_permission_matrix.sql')
  const actions=read('app/actions/company-team.ts')
  const onboarding=read('app/onboarding/page.tsx')
  assert.match(sql,/company_member_invites/)
  assert.match(sql,/invite_existing_user_to_company/)
  assert.match(sql,/respond_company_member_invite/)
  assert.match(sql,/p_decision not in \('accept','reject'\)/)
  assert.match(sql,/user already belongs to a company/)
  assert.match(actions,/inviteExistingCompanyMember/)
  assert.match(onboarding,/Mevcut Bir Şirkete Katıl/)
})

test('approval assignees require the matching functional permission',()=>{
  const sql=read('supabase/migrations/052_company_role_permission_matrix.sql')
  assert.match(sql,/approval\.manager/)
  assert.match(sql,/approval\.budget/)
  assert.match(sql,/approval\.legal/)
  assert.match(sql,/approval\.final/)
  assert.match(sql,/approver lacks required functional permission/)
  assert.match(sql,/approval\.manage/)
})

test('transaction operations are permission-gated at database boundary',()=>{
  const sql=read('supabase/migrations/052_company_role_permission_matrix.sql')
  assert.match(sql,/transaction\.view/)
  assert.match(sql,/transaction\.operate/)
  assert.match(sql,/transaction\.confirm/)
  assert.match(sql,/transaction\.dispute/)
  assert.match(sql,/trade\.create permission required/)
  assert.match(sql,/trade\.respond permission required/)
  assert.match(sql,/trade\.accept/)
  assert.match(sql,/transaction\.confirm permission required for completion/)
})

test('team UI exposes roles permissions invitations and admin controls',()=>{
  const page=read('app/firma/page.tsx')
  const nav=read('components/RoleNav.tsx')
  assert.match(page,/Ekip & Yetki Matrisi/)
  assert.match(page,/Davet Gönder/)
  assert.match(page,/Rolleri Kaydet/)
  assert.match(page,/Şirket Admini Yap/)
  assert.match(page,/Efektif izinleri göster/)
  assert.match(nav,/href:'\/firma',label:'Şirket Merkezi'/)
})
