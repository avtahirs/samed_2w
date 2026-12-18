import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const engine=read('supabase/migrations/150_strict_platform_moderation.sql')
const hardening=read('supabase/migrations/151_moderation_false_positive_hardening.sql')

test('strict moderation has central tables, decisions and repeat-offender state',()=>{
  assert.match(engine,/create table if not exists public\.moderation_rules/)
  assert.match(engine,/create table if not exists public\.moderation_events/)
  assert.match(engine,/create table if not exists public\.moderation_user_state/)
  assert.match(engine,/create table if not exists public\.moderation_reports/)
  assert.match(engine,/moderate_and_record_user_text/)
  assert.match(engine,/restricted_until/)
})

test('strict moderation covers core communication surfaces at database level',()=>{
  for(const table of [
    'messages','admin_message_entries','content_posts','content_comments','market_posts',
    'market_responses','job_postings','job_applications','support_cases','provider_ratings',
    'transaction_room_notes','transaction_cases'
  ]) assert.match(engine,new RegExp('trg_moderate_'+table.replaceAll('_','_')))
})

test('application actions call the central moderation gate',()=>{
  const content=read('app/actions/content.ts')
  const work=read('app/actions/work.ts')
  const core=read('app/actions/core.ts')
  const room=read('app/actions/transaction-room.ts')
  assert.match(content,/enforceUserTextModeration\(supabase,'content\.post'/)
  assert.match(content,/enforceUserTextModeration\(supabase,'content\.comment'/)
  assert.match(work,/enforceUserTextModeration\(supabase,'work\.job'/)
  assert.match(work,/enforceUserTextModeration\(supabase,'work\.application'/)
  assert.match(room,/if\(layer==='shared'\)await enforceUserTextModeration\(supabase,'operations\.message',\[body\]\)\s*const \{error\}=await supabase\.rpc\('add_transaction_room_note'/)
  assert.match(core,/enforceUserTextModeration\(supabase,'market\.post'/)
  assert.match(core,/enforceUserTextModeration\(supabase,'market\.response'/)
})

test('moderation is separately delegable and has an admin center',()=>{
  const access=read('lib/platform-admin.ts')
  const nav=read('components/RoleNav.tsx')
  const page=read('app/admin/moderasyon/page.tsx')
  assert.match(access,/'moderation\.view','moderation\.manage'/)
  assert.match(nav,/\/admin\/moderasyon/)
  assert.match(page,/MODERASYON & GÜVENLİK/)
  assert.match(page,/Yanlış Pozitif/)
})

test('hardening removes an ambiguous Turkish word and catches obfuscation',()=>{
  assert.match(hardening,/term='alçak'/)
  assert.match(hardening,/'compact','siktir'/)
  assert.match(hardening,/'compact','seni öldür'/)
  assert.match(hardening,/'compact','fuckyou'/)
})
