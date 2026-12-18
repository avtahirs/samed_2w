import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('transaction result levels progress from declaration to mutual confirmation to documented result',()=>{
  const sql=read('supabase/migrations/061_transaction_result_evidence_levels.sql')
  assert.match(sql,/level_code:='declared'/)
  assert.match(sql,/level_code:='mutual'/)
  assert.match(sql,/level_code:='documented'/)
  assert.match(sql,/level_code:='disputed'/)
})

test('mutual result requires matching party declarations',()=>{
  const sql=read('supabase/migrations/061_transaction_result_evidence_levels.sql')
  assert.match(sql,/mine\.id is not null and theirs\.id is not null and mine\.result_code=theirs\.result_code/)
  assert.match(sql,/Beyanlar uyuşmuyor/)
})

test('documented result requires evidence on top of matching declarations',()=>{
  const sql=read('supabase/migrations/061_transaction_result_evidence_levels.sql')
  assert.match(sql,/agree and ev_count>0/)
  assert.match(sql,/Belge destekli karşılıklı teyit/)
  assert.match(sql,/transaction_result_evidence/)
})

test('result declaration and evidence are permission-aware and auditable',()=>{
  const sql=read('supabase/migrations/061_transaction_result_evidence_levels.sql')
  assert.match(sql,/transaction\.confirm/)
  assert.match(sql,/transaction\.operate/)
  assert.match(sql,/transaction_result_declared/)
  assert.match(sql,/transaction_result_evidence_added/)
  assert.match(sql,/audit_logs/)
})

test('evidence-linked documents cannot be deleted from transaction room',()=>{
  const sql=read('supabase/migrations/061_transaction_result_evidence_levels.sql')
  assert.match(sql,/guard_transaction_evidence_document_delete/)
  assert.match(sql,/evidence-linked transaction document cannot be deleted/)
})

test('transaction room shows result levels and evidence upload',()=>{
  const page=read('app/islemler/[id]/page.tsx')
  const actions=read('app/actions/transaction-room.ts')
  assert.match(page,/KANIT DÜZEYLİ SONUÇ/)
  assert.match(page,/1 · Beyan/)
  assert.match(page,/2 · Karşılıklı Teyit/)
  assert.match(page,/3 · Belge Destekli/)
  assert.match(page,/Sonuç Beyanını Kaydet/)
  assert.match(page,/Sonuç kanıtı ekle/)
  assert.match(actions,/declareTransactionResult/)
  assert.match(actions,/uploadTransactionResultEvidence/)
})
