import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('admin reporting has subscription history revenue ledger and Credit purchase records',()=>{
  const sql=read('supabase/migrations/074_admin_reporting_revenue.sql')
  assert.match(sql,/billing_subscription_events/)
  assert.match(sql,/platform_revenue_events/)
  assert.match(sql,/admin_record_subscription_payment/)
  assert.match(sql,/admin_record_credit_purchase/)
  assert.match(sql,/admin_record_other_revenue/)
  assert.match(sql,/admin_reporting_snapshot/)
})

test('admin reporting page shows daily monthly company Credit and revenue details',()=>{
  const page=read('app/admin/raporlar/page.tsx')
  assert.match(page,/Günlük Yönetim Özeti/)
  assert.match(page,/Aylık Yönetim Özeti/)
  assert.match(page,/Kim Abone Oldu/)
  assert.match(page,/Kimden Ne Kazanıldı/)
  assert.match(page,/Credit Satışı Kaydet/)
})

test('admin messaging has personal company and admin reply flows',()=>{
  const sql=read('supabase/migrations/075_admin_messaging.sql')
  assert.match(sql,/admin_message_threads/)
  assert.match(sql,/admin_message_entries/)
  assert.match(sql,/open_admin_message_thread/)
  assert.match(sql,/reply_admin_message_thread/)
  assert.match(sql,/admin_reply_message_thread/)
  assert.match(sql,/is_company_member/)
})

test('messaging is linked from global and admin navigation',()=>{
  const header=read('components/BrandHeader.tsx')
  const nav=read('components/RoleNav.tsx')
  const notifications=read('app/notifications/page.tsx')
  assert.match(header,/messageHref=canManageMessages\?'\/admin\/mesajlar':'\/admin-mesajlari'/)
  assert.match(header,/<Link\s+href=\{messageHref\}/)
  assert.match(nav,/href:'\/admin\/mesajlar',label:'Mesaj Merkezi'/)
  assert.match(nav,/href:'\/admin\/raporlar',label:'Finansal Raporlar & Gelir'/)
  assert.match(notifications,/admin_message_thread/)
})


test('reporting supports explicit refunds so net revenue is not overstated',()=>{
  const sql=read('supabase/migrations/076_admin_revenue_refunds.sql')
  const page=read('app/admin/raporlar/page.tsx')
  assert.match(sql,/p_type='refund'/)
  assert.match(sql,/p_amount>=0/)
  assert.match(page,/İade \/ Gelir Düzeltmesi/)
  assert.match(page,/net geliri düşürür/)
})


test('subscription payment reporting is separated from mere plan changes',()=>{
  const sql=read('supabase/migrations/078_subscription_payment_reporting.sql')
  const page=read('app/admin/raporlar/page.tsx')
  assert.match(sql,/subscription_payments/)
  assert.match(sql,/revenue_type='subscription'/)
  assert.match(page,/Abonelik ödemesi/)
})

test('company-context admin messages remain private to the sender and administrators',()=>{
  const sql=read('supabase/migrations/077_admin_message_privacy.sql')
  assert.match(sql,/public\.is_admin\(\) or opened_by=auth\.uid\(\)/)
  assert.match(sql,/t\.opened_by=auth\.uid\(\)/)
  assert.doesNotMatch(sql,/is_company_member\(t\.company_id\)/)
})
