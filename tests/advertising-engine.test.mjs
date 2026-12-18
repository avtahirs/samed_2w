import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const engine=read('supabase/migrations/099_advertising_sponsorship_engine.sql')
const attribution=read('supabase/migrations/100_advertising_conversion_attribution.sql')
const deep=read('supabase/migrations/101_advertising_deep_conversion_attribution.sql')

test('advertising has exactly three user-facing commercial products',()=>{
  assert.match(engine,/\('boost','Öne Çıkar'/)
  assert.match(engine,/\('targeted','Hedefli Tanıtım'/)
  assert.match(engine,/\('sponsorship','Sponsorluk'/)
  assert.doesNotMatch(engine,/Sponsorlu Keşfet','/)
  assert.doesNotMatch(engine,/Sponsorlu Akış','/)
})

test('advertising supports company and person owners with separate wallets',()=>{
  assert.match(engine,/owner_kind in \('company','person'\)/)
  assert.match(engine,/create table if not exists public\.personal_credit_wallets/)
  assert.match(engine,/public\.company_credit_wallets/)
  assert.match(engine,/professional_profile/)
})

test('paid visibility is isolated from trust and verification scoring',()=>{
  assert.match(engine,/Advertising buys visibility, never trust, verification, capability or transaction ranking/)
  assert.doesNotMatch(engine,/update public\.company_category_verifications/)
  assert.doesNotMatch(engine,/update public\.company_compliance_checks/)
  assert.doesNotMatch(engine,/update public\.transaction_performance/)
})

test('targeted promotion charges qualified clicks and deduplicates events',()=>{
  assert.match(engine,/billing_model='qualified_click' and p_event_type='qualified_click'/)
  assert.match(engine,/dedupe_key text not null unique/)
  assert.match(engine,/c\.owner_user_id=auth\.uid\(\)/)
  assert.match(engine,/public\.is_company_member\(c\.owner_company_id\)/)
})

test('advertising delivery is relevance and quality gated',()=>{
  assert.match(engine,/quality_floor/)
  assert.match(engine,/target_cities/)
  assert.match(engine,/target_countries/)
  assert.match(engine,/target_sectors/)
  assert.match(engine,/frequency_cap_daily/)
  assert.match(engine,/public_active_ad_slots/)
})

test('campaign conversion funnel reaches transaction outcomes',()=>{
  assert.match(attribution,/connect','offer','accept','application','transaction/)
  assert.match(deep,/record_market_response_ad_accept/)
  assert.match(deep,/record_market_transaction_ad_conversion/)
  assert.match(deep,/record_job_application_ad_accept/)
  const core=read('app/actions/core.ts')
  const work=read('app/actions/work.ts')
  assert.match(core,/p_job_type:'ad\.attribution\.direct'/)
  assert.match(core,/p_job_type:'ad\.attribution\.market_accept'/)
  assert.match(core,/p_job_type:'ad\.attribution\.market_transaction'/)
  assert.match(work,/record_job_application_ad_accept/)
})

test('admin advertising permissions are separately delegable',()=>{
  const access=read('lib/platform-admin.ts')
  assert.match(access,/'advertising\.view','advertising\.manage'/)
  assert.match(access,/Reklam & Sponsorluk/)
  assert.match(engine,/'advertising\.view','advertising\.manage'/)
})

test('campaign and admin surfaces exist and sponsored content is labelled',()=>{
  const userPage=read('app/tanitim/page.tsx')
  const adminPage=read('app/admin/reklam/page.tsx')
  const card=read('components/SponsoredCard.tsx')
  const discover=read('components/DiscoveryFeed.tsx')
  const feed=read('app/akis/page.tsx')
  const work=read('app/work/page.tsx')
  assert.match(userPage,/Öne Çıkar/)
  assert.match(userPage,/Hedefli Tanıtım/)
  assert.match(userPage,/Sponsorluk/)
  assert.match(adminPage,/REKLAM & SPONSORLUK/)
  assert.match(card,/TANITIM/)
  assert.match(discover,/SponsoredPlacement/)
  assert.match(feed,/SponsoredPlacement/)
  assert.match(work,/SponsoredPlacement/)
})

test('personal campaign center filters campaigns to the signed-in owner scopes',()=>{
  const page=read('app/tanitim/page.tsx')
  assert.match(page,/owner_user_id\.eq\.'\+user\.id/)
  assert.match(page,/owner_company_id\.eq\.'\+companyId/)
})

test('sponsored public profiles expose no email or phone fields',()=>{
  const company=read('app/sirket/[id]/page.tsx')
  const person=read('app/kullanici/[id]/page.tsx')
  assert.doesNotMatch(company,/email|phone/i)
  assert.doesNotMatch(person,/email|phone/i)
})


test('advertising financial reporting reaches owner and advertising panels',()=>{
  const financial=read('supabase/migrations/149_advertising_financial_reporting.sql')
  const adminPage=read('app/admin/reklam/page.tsx')
  const reports=read('app/admin/raporlar/page.tsx')
  const actions=read('app/actions/advertising.ts')
  const exportRoute=read('app/admin/reklam/export/route.ts')
  assert.match(financial,/admin_advertising_financial_snapshot/)
  assert.match(financial,/revenue_subtype/)
  assert.match(financial,/advertising_campaign_id/)
  assert.match(financial,/admin_record_advertising_payment/)
  assert.match(adminPage,/GELİR MİMARİSİ/)
  assert.match(adminPage,/Öne Çıkar · Hedefli Tanıtım · Sponsorluk/)
  assert.match(reports,/REKLAM & SPONSORLUK/)
  assert.match(reports,/Credit satın alma tahsilatı/)
  assert.match(actions,/admin_record_advertising_payment/)
  assert.match(exportRoute,/Gelir Alt Türü/)
})
