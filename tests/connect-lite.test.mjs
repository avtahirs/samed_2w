import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('Connect Lite is context-bound and cannot become free-form messaging',()=>{
  const sql=read('supabase/migrations/059_connect_lite.sql')
  assert.match(sql,/context_type text not null check\(context_type in \('market_response','transaction_room'\)\)/)
  assert.match(sql,/connect_context_exactly_one/)
  assert.doesNotMatch(sql,/message_body|chat_thread|conversation_id/)
})

test('Connect permissions separate request and response authority',()=>{
  const sql=read('supabase/migrations/059_connect_lite.sql')
  assert.match(sql,/connect\.request/)
  assert.match(sql,/connect\.respond/)
  assert.match(sql,/connect\.request permission required/)
  assert.match(sql,/Connect response permission required/)
})

test('Connect scheduling validates time duration and https meeting links',()=>{
  const sql=read('supabase/migrations/059_connect_lite.sql')
  assert.match(sql,/interval '90 days'/)
  assert.match(sql,/duration_minutes between 15 and 120/)
  assert.match(sql,/meeting_url ~\* '\^https:\/\/'/)
  assert.match(sql,/Connect meeting URL must use https/)
})

test('Connect sessions are auditable and notify the relevant parties',()=>{
  const sql=read('supabase/migrations/059_connect_lite.sql')
  for(const action of [
    'connect_session_requested','connect_session_accepted','connect_session_declined',
    'connect_session_updated','connect_session_cancelled','connect_session_completed'
  ]) assert.match(sql,new RegExp(action))
  assert.match(sql,/connect_request/)
  assert.match(sql,/connect_accepted/)
  assert.match(sql,/connect_cancelled/)
})

test('Connect center and detail are exposed in the business UI',()=>{
  const center=read('app/connect/page.tsx')
  const detail=read('app/connect/[id]/page.tsx')
  const nav=read('components/HeaderContextNav.tsx')
  assert.match(center,/WEONDU CONNECT/)
  assert.match(center,/İş Bağlantılı Görüşmeler/)
  assert.match(detail,/Connect merkezine dön/)
  assert.match(detail,/Görüşmeye Katıl/)
  assert.match(nav,/href="\/connect"/)
  assert.doesNotMatch(nav,/Mesajlar/)
})

test('Connect request entry points exist in opportunities and transaction rooms',()=>{
  const opportunity=read('app/firsatlar/[id]/page.tsx')
  const room=read('app/islemler/[id]/page.tsx')
  assert.match(opportunity,/ConnectRequestForm marketResponseId/)
  assert.match(room,/ConnectRequestForm operationId/)
  assert.match(room,/bağımsız sohbet veya sosyal mesajlaşma alanı oluşturmaz/)
})

test('Connect browser forms convert local datetime to ISO before server submission',()=>{
  const forms=read('components/ConnectForms.tsx')
  assert.match(forms,/isoFromLocal/)
  assert.match(forms,/localInputValue/)
  assert.match(forms,/toISOString\(\)/)
  assert.match(forms,/type="datetime-local"/)
})
