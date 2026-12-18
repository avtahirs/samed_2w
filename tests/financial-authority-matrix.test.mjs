import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('financial authority matrix separates decision type currency and member ceilings',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  for(const token of [
    'company_financial_authority_settings',
    'company_member_financial_authorities',
    'trade_accept','approval_manager','approval_budget','approval_legal',
    'approval_final','milestone_confirm','transaction_complete',
    "'TRY','USD','EUR','GBP'"
  ]) assert.ok(sql.includes(token),token)
})

test('matrix is opt-in and transaction enforcement status is frozen at room creation',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  assert.match(sql,/enabled boolean not null default false/)
  assert.match(sql,/transaction_financial_authority_controls/)
  assert.match(sql,/capture_transaction_financial_authority_control/)
  assert.match(sql,/after insert on public\.transaction_rooms/)
  assert.match(sql,/on conflict\(operation_id,company_id\) do nothing/)
  assert.match(sql,/company_user_operation_financial_authorized/)
})

test('financial context uses full module-specific commercial exposure',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  assert.match(sql,/market_accepted_terms/)
  assert.match(sql,/q\.estimate_max/)
  assert.match(sql,/ro\.daily_rate \* rr\.quantity \* \(\(rr\.ends_on-rr\.starts_on\)\+1\) \+ ro\.deposit \+ ro\.delivery_fee/)
  assert.match(sql,/coalesce\(o\.amount,l\.asking_price\)/)
})

test('offer acceptance is protected across market service rental and transfer',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  assert.match(sql,/create or replace function public\.accept_market_response/)
  assert.match(sql,/create or replace function public\.accept_quote/)
  assert.match(sql,/create or replace function public\.accept_rental_offer/)
  assert.match(sql,/create or replace function public\.accept_transfer_offer/)
  assert.match(sql,/financial authority limit exceeded for trade acceptance/)
  assert.match(sql,/financial authority limit exceeded for service quote acceptance/)
  assert.match(sql,/financial authority limit exceeded for rental acceptance/)
  assert.match(sql,/financial authority limit exceeded for transfer acceptance/)
})

test('internal approvals milestones and closeout enforce monetary authority',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  assert.match(sql,/authority_action:=case s\.step_code/)
  assert.match(sql,/financial authority limit exceeded for internal approval/)
  assert.match(sql,/financial authority limit exceeded for milestone confirmation/)
  assert.match(sql,/financial authority limit exceeded for transaction completion/)
})

test('authority escalation can identify higher-authority company members',()=>{
  const sql=read('supabase/migrations/054_financial_authority_matrix.sql')
  const room=read('app/islemler/[id]/page.tsx')
  assert.match(sql,/financial_authority_candidates_for_operation/)
  assert.match(sql,/company_user_has_permission/)
  assert.match(room,/Bu tutar için tanımlı yetkili bulunamadı/)
  assert.match(room,/authority-escalation-list/)
})

test('financial authority management UI is reachable and supports activation and limits',()=>{
  const page=read('app/firma/page.tsx')
  const actions=read('app/actions/company-authority.ts')
  const nav=read('components/RoleNav.tsx')
  assert.match(page,/Yetki \/ Harcama Limitleri/)
  assert.match(page,/\{!!canAuthorityManage&&<>/)
  assert.match(page,/<ActionForm action=\{setFinancialAuthorityMatrixEnabled\}/)
  assert.match(page,/Matrisi Etkinleştir/)
  assert.match(page,/Yetki Limitini Kaydet/)
  assert.match(page,/Kur Çevrimi Yok/)
  assert.match(actions,/saveFinancialAuthority/)
  assert.match(actions,/setFinancialAuthorityMatrixEnabled/)
  assert.match(nav,/href:'\/firma',label:'Şirket Merkezi'/)
})
