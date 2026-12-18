import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('delegation model separates header functional permissions and financial authorities',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  for(const token of [
    'company_delegations','company_delegated_permissions',
    'company_delegated_financial_authorities','company_four_eyes_settings',
    'delegator_user_id','delegate_user_id','starts_at','ends_at'
  ]) assert.match(sql,new RegExp(token))
})

test('delegation cannot bootstrap governance rights or exceed 180 days',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/company_user_has_permission_direct/)
  assert.match(sql,/company\.delegation_manage/)
  assert.match(sql,/ends_at<=starts_at\+interval '180 days'/)
  assert.match(sql,/permission cannot be delegated/)
  assert.doesNotMatch(sql,/company\.members_manage','company\.delegation_manage'/)
})

test('delegated financial authority remains capped by delegator current direct authority',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/company_user_direct_financial_authorized/)
  assert.match(sql,/company_user_delegated_financial_authorized/)
  assert.match(sql,/delegated authority cannot exceed delegator limit/)
  assert.match(sql,/delegator_row\.max_amount/)
  assert.match(sql,/delegator lacks functional permission for financial authority/)
})

test('effective functional permissions include only live delegations backed by current direct authority',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/create or replace function public\.company_user_has_permission/)
  assert.match(sql,/d\.status='active'/)
  assert.match(sql,/clock_timestamp\(\)>=d\.starts_at/)
  assert.match(sql,/clock_timestamp\(\)<d\.ends_at/)
  assert.match(sql,/company_user_has_permission_direct\(\s*p_company,d\.delegator_user_id,p_permission/s)
})

test('four-eyes cannot be enabled for one-person companies',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/four-eyes rule requires at least two active company members/)
  assert.match(sql,/select count\(\*\)[\s\S]*from public\.company_members/)
})

test('four-eyes is enforced by database triggers for trade approval milestone and completion',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  for(const token of [
    'trg_four_eyes_market_accept','trg_four_eyes_service_accept',
    'trg_four_eyes_rental_accept','trg_four_eyes_transfer_accept',
    'trg_four_eyes_internal_approval','trg_four_eyes_milestone',
    'trg_four_eyes_market_complete','trg_four_eyes_service_complete',
    'trg_four_eyes_rental_complete','trg_four_eyes_transfer_complete'
  ]) assert.match(sql,new RegExp(token))
  assert.match(sql,/transaction_company_initiator/)
})

test('provider-side offer maker is captured prospectively without fabricating historical actors',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/alter table public\.quotes add column if not exists created_by/)
  assert.match(sql,/alter table public\.rental_offers add column if not exists created_by/)
  assert.match(sql,/capture_offer_creator/)
  assert.doesNotMatch(sql,/update public\.quotes set created_by/)
  assert.doesNotMatch(sql,/update public\.rental_offers set created_by/)
})

test('Company center contains delegation and four-eyes management in team section',()=>{
  const page=read('app/firma/page.tsx')
  const actions=read('app/actions/company-governance.ts')
  assert.match(page,/VEKÂLET & DÖRT GÖZ/)
  assert.match(page,/Geçici Yetki Devri ve Görev Ayrılığı/)
  assert.match(page,/Geçici Vekâlet Oluştur/)
  assert.match(page,/Dört Göz Kuralını Kaydet/)
  assert.match(page,/Vekâleti İptal Et/)
  assert.match(actions,/createCompanyDelegation/)
  assert.match(actions,/revokeCompanyDelegation/)
  assert.match(actions,/setCompanyFourEyes/)
})

test('delegation actions refresh Company center and transaction state',()=>{
  const actions=read('app/actions/company-governance.ts')
  assert.match(actions,/revalidatePath\('\/firma'\)/)
  assert.match(actions,/revalidatePath\('\/islemler'\)/)
})


test('non-admin governance manager cannot create delegation on behalf of another member',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/only company admin may create a delegation on behalf of another member/)
  assert.match(sql,/delegator<>auth\.uid\(\)/)
  assert.match(sql,/company_member_is_base_admin/)
})

test('company-wide four-eyes configuration is reserved to company admins',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  const page=read('app/firma/page.tsx')
  assert.match(sql,/only company admin may change four-eyes settings/)
  assert.match(page,/Şirket çapındaki dört göz ayarını yalnız şirket admini değiştirebilir/)
})

test('delegated internal approval accepts only the assigned approvers live delegate',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/company_user_is_live_delegate_for_permission/)
  assert.match(sql,/not assigned approver or live delegate/)
  assert.match(sql,/company_user_operation_financial_authorized_from_delegator/)
  assert.match(sql,/assigned_approver/)
  assert.match(sql,/acted_as_delegate/)
})

test('pending internal approval inbox includes valid delegates',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/create or replace function public\.my_pending_internal_approvals/)
  assert.match(sql,/s\.approver_user_id=auth\.uid\(\)/)
  assert.match(sql,/company_user_is_live_delegate_for_permission/)
})

test('internal four-eyes separates both chain preparer and transaction initiator from approver',()=>{
  const sql=read('supabase/migrations/055_delegation_four_eyes.sql')
  assert.match(sql,/ch\.created_by=auth\.uid\(\)/)
  assert.match(sql,/preparer or transaction initiator cannot approve/)
})


test('Transaction Room explains four-eyes separation and links back to Company authority matrix',()=>{
  const page=read('app/islemler/[id]/page.tsx')
  assert.match(page,/Dört Göz Kuralı Nasıl Çalışır\?/)
  assert.match(page,/Veritabanı seviyesinde uygulanır/)
  assert.match(page,/(İşlemi|işlemi) başlatan veya kurum içi onay zincirini hazırlayan kişi/)
  assert.match(page,/href="\/firma#ekip"/)
})
