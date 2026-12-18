import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('external payment status records off-platform payment without handling funds',()=>{
  const sql=read('supabase/migrations/060_external_payment_status.sql')
  assert.match(sql,/transaction_external_payments/)
  assert.match(sql,/status text not null default 'pending'/)
  assert.match(sql,/declared_paid/)
  assert.match(sql,/confirmed/)
  assert.match(sql,/disputed/)
  assert.doesNotMatch(sql,/escrow_account|wallet_balance|charge_customer|capture_payment/)
})

test('external payment workflow separates payer declaration and payee confirmation',()=>{
  const sql=read('supabase/migrations/060_external_payment_status.sql')
  assert.match(sql,/c<>p\.payer_company_id/)
  assert.match(sql,/c<>p\.payee_company_id/)
  assert.match(sql,/declare_external_payment_paid/)
  assert.match(sql,/confirm_external_payment_received/)
  assert.match(sql,/payment declaration not permitted/)
  assert.match(sql,/payment confirmation not permitted/)
})

test('external payment disputes are explicit and audited',()=>{
  const sql=read('supabase/migrations/060_external_payment_status.sql')
  assert.match(sql,/dispute_external_payment/)
  assert.match(sql,/payment dispute note must be 10–2000 characters/)
  assert.match(sql,/external_payment_disputed/)
  assert.match(sql,/audit_logs/)
})

test('payment evidence uses the existing shared transaction document room',()=>{
  const sql=read('supabase/migrations/060_external_payment_status.sql')
  assert.match(sql,/transaction_external_payment_evidence/)
  assert.match(sql,/transaction_room_documents/)
  assert.match(sql,/layer,title,storage_path,mime_type,file_size/)
  assert.match(sql,/payment_receipt/)
  assert.match(sql,/bank_confirmation/)
  assert.match(sql,/invoice/)
})

test('transaction room UI exposes declaration confirmation dispute and evidence upload',()=>{
  const page=read('app/islemler/[id]/page.tsx')
  const actions=read('app/actions/transaction-room.ts')
  assert.match(page,/HARİCÎ ÖDEME DURUMU/)
  assert.match(page,/WEONDU ödeme hizmeti değildir/)
  assert.match(page,/Ödendi Beyanı Ver/)
  assert.match(page,/Ödeme Alındı Olarak Teyit Et/)
  assert.match(page,/Ödeme Durumunu Uyuşmazlık Olarak İşaretle/)
  assert.match(page,/Ödeme kanıtı ekle/)
  assert.match(actions,/declareExternalPaymentPaid/)
  assert.match(actions,/confirmExternalPaymentReceived/)
  assert.match(actions,/disputeExternalPayment/)
  assert.match(actions,/uploadExternalPaymentEvidence/)
})

test('external payment snapshot is permission-aware',()=>{
  const sql=read('supabase/migrations/060_external_payment_status.sql')
  assert.match(sql,/external_payment_snapshot/)
  assert.match(sql,/transaction\.operate/)
  assert.match(sql,/transaction\.confirm/)
  assert.match(sql,/transaction\.dispute/)
  assert.match(sql,/can_declare_paid/)
  assert.match(sql,/can_confirm_received/)
  assert.match(sql,/can_add_evidence/)
})
