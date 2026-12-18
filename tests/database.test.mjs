import test from 'node:test'
import assert from 'node:assert/strict'
import { database, asUser } from './helpers/database.mjs'

const db=await database()
const ids=Object.fromEntries(['customer','outsider','provider','competitor','pending','admin','spoof','professional'].map((n,i)=>[n,`10000000-0000-4000-8000-${String(i+1).padStart(12,'0')}`]))
const user=(name,sql,params=[])=>asUser(db,ids[name],sql,params)
const scalar=async(result)=>Object.values((await result).rows[0])[0]
async function deny(promise) {
  await assert.rejects(promise,e=>['42501','P0001','23514','23505'].includes(e.code))
}
async function finishMilestones(operation){
  const room=(await db.query('select owner_company_id,counterparty_company_id from transaction_rooms where operation_id=$1',[operation])).rows[0]
  const actorFor=(companyId)=>{
    const entry=Object.entries(companies).find(([,id])=>id===companyId)
    if(!entry)throw new Error('No test actor for milestone company '+companyId)
    return entry[0]
  }
  const ownerActor=actorFor(room.owner_company_id)
  const counterActor=actorFor(room.counterparty_company_id)
  const rows=(await db.query('select * from transaction_milestones where operation_id=$1 order by sort_order',[operation])).rows
  for(const m of rows){
    if(m.milestone_code==='offer_accepted'||!m.is_required)continue
    const firstActor=m.responsible_company_id?actorFor(m.responsible_company_id):ownerActor
    const secondActor=firstActor===ownerActor?counterActor:ownerActor
    if(m.document_required){
      const firstCompany=companies[firstActor]
      const path=`${operation}/shared/${firstCompany}/${m.milestone_code}.pdf`
      await user(firstActor,"insert into storage.objects(bucket_id,name,owner_id) values('transaction-room-docs',$1,$2)",[path,ids[firstActor]])
      await user(firstActor,"select register_transaction_room_document_v2($1,'shared',$2,$3,'application/pdf',100,$4)",[operation,m.title+' kanıtı',path,m.milestone_code])
    }
    await user(firstActor,'select confirm_transaction_milestone($1,$2)',[operation,m.milestone_code])
    await user(secondActor,'select confirm_transaction_milestone($1,$2)',[operation,m.milestone_code])
  }
}
let companies={}, providers={}, request,quote,job,warranty,latestReport
await test('signup metadata cannot grant admin; invalid role falls back to customer; consent evidence persists without invite code',async()=>{
  for(const [name,id] of Object.entries(ids)) await db.query('insert into auth.users(id,email,raw_user_meta_data) values($1,$2,$3)',[id,`${name}@example.test`,{role:name==='spoof'?'admin':name==='professional'?'professional':['provider','competitor','pending'].includes(name)?'provider':'customer',full_name:name,terms_version:'2026-10-01',privacy_version:'2026-10-01',provider_terms_version:'2026-10-01'}])
  assert.equal(await scalar(db.query('select role from public.profiles where id=$1',[ids.spoof])),'customer')
  assert.equal(await scalar(db.query("select count(*)::int from legal_consents where user_id=$1",[ids.provider])),3)
  await db.query("update profiles set role='admin' where id=$1",[ids.admin])
  await db.query("insert into platform_owners(user_id) values($1) on conflict(user_id) do update set active=true",[ids.admin])
})
await test('all portable ordered migrations execute in PGlite; every public table has RLS',async()=>{
  assert.equal(await scalar(db.query("select count(*)::int from pg_tables where schemaname='public' and not rowsecurity")),0)
})
await test('legacy authenticated RPC surface is revoked',async()=>{
  const legacy=[
    "create_company_for_current_user(text,text)",
    "create_content_post(text,text,text,uuid,uuid)",
    "create_content_post_v2(text,text,text,uuid,uuid,text,text)",
    "create_job_posting(text,text,text,text,text,text,text,text,date)",
    "create_market_post(text,text,text,text,numeric,text,text,date,date)",
    "create_market_post_v2(text,text,text,text,numeric,text,text,date,date,text,text)",
    "create_market_post_v3(text,text,text,text,numeric,text,text,date,date,text[],text[])",
    "create_repair_request(text,text,text,text,text,text,urgency_level,text,numeric)",
    "update_account_settings(text,text,text,text,text,text)",
    "work_job_applicants(uuid)"
  ]
  for(const signature of legacy){
    assert.equal(await scalar(db.query("select has_function_privilege('authenticated',$1,'EXECUTE')",[signature])),false,signature)
  }
})

await test('onboarding creates one owned company; no arbitrary membership or duplicate onboarding',async()=>{
  for(const n of ['customer','outsider','provider','competitor','pending']) companies[n]=await scalar(user(n,"select create_company_profile_for_current_user($1,'İstanbul',null,null,null,null,null,null)",[n]))
  for(const n of ['provider','competitor','pending']) providers[n]=await scalar(db.query('select id from service_providers where company_id=$1',[companies[n]]))
  await deny(user('customer',"select create_company_profile_for_current_user('duplicate','Ankara',null,null,null,null,null,null)"))
  await deny(user('outsider',"insert into company_members(company_id,user_id) values($1,$2)",[companies.customer,ids.outsider]))
  await deny(user('admin',"select create_company_profile_for_current_user('Admin','Ankara',null,null,null,null,null,null)"))
})

await test('profile-document storage policies isolate owners without blocking other buckets',async()=>{
  const path=`${ids.customer}/person/storage-policy-test.pdf`
  const bucket='profile-documents'
  const readObject='select name from storage.objects where bucket_id=$1 and name=$2'
  const deleteObject='delete from storage.objects where bucket_id=$1 and name=$2 returning name'
  const params=[bucket,path]

  for(const role of ['anon','authenticated']){
    assert.equal(await scalar(db.query("select has_schema_privilege($1,'weondu_profile_document_policy','USAGE')",[role])),false)
  }
  assert.equal(await scalar(user('provider',"select count(*)::int from storage.objects where bucket_id='provider-docs'")),0)
  await deny(user('customer','select * from public.profile_documents'))
  await user('customer','insert into storage.objects(bucket_id,name,owner_id) values($1,$2,$3)',[...params,ids.customer])
  const documentId=await scalar(user('customer',`select public.save_profile_document(
    'person',null,'diploma','Synthetic policy check',null,null,null,null,$1,null,'application/pdf',false
  )`,[path]))
  assert.equal(await scalar(user('customer',readObject,params)),path)
  assert.equal((await user('outsider',readObject,params)).rows.length,0)
  assert.equal((await user('customer',deleteObject,params)).rows.length,0)

  // The local harness omits Supabase Storage's anonymous SELECT privilege.
  // Grant only that privilege on the disposable test table to exercise RLS.
  await db.exec('grant select on storage.objects to anon')
  try{
    assert.equal((await asUser(db,null,readObject,params)).rows.length,0)
    await user('customer','select public.set_profile_document_visibility($1,true)',[documentId])
    assert.equal(await scalar(asUser(db,null,readObject,params)),path)
    assert.equal((await user('outsider',deleteObject,params)).rows.length,0)
    await user('customer','select public.set_profile_document_visibility($1,false)',[documentId])
    assert.equal((await asUser(db,null,readObject,params)).rows.length,0)
  }finally{
    await db.exec('revoke select on storage.objects from anon')
  }

  await deny(user('outsider','select public.delete_profile_document_record($1)',[documentId]))
  assert.equal(await scalar(user('customer','select public.delete_profile_document_record($1)',[documentId])),path)
  assert.equal(await scalar(user('customer',deleteObject,params)),path)

  const companyId=companies.customer
  const companyPath=`${ids.customer}/company/${companyId}/storage-policy-test.pdf`
  const companyParams=[bucket,companyPath]
  await user('customer','insert into storage.objects(bucket_id,name,owner_id) values($1,$2,$3)',[...companyParams,ids.customer])
  const companyDocumentId=await scalar(user('customer',`select public.save_profile_document(
    'company',$1,'company_certificate','Synthetic company policy check',null,null,null,null,$2,null,'application/pdf',false
  )`,[companyId,companyPath]))
  // Exercise the company rule independently of the object's uploader.
  await db.query('update storage.objects set owner_id=$3 where bucket_id=$1 and name=$2',[...companyParams,ids.competitor])
  assert.equal(await scalar(user('customer',readObject,companyParams)),companyPath)
  assert.equal((await user('outsider',readObject,companyParams)).rows.length,0)
  await user('customer','select public.delete_profile_document_record($1)',[companyDocumentId])
  await db.query('delete from storage.objects where bucket_id=$1 and name=$2',companyParams)
})

await test('WEONDU Work supports professional profile, job posting, application privacy and closed-job access without RLS recursion',async()=>{
  assert.equal(await scalar(db.query('select role from public.profiles where id=$1',[ids.professional])),'professional')
  await user('professional',`select upsert_professional_profile(
    'İhracat Satış Uzmanı','İstanbul','TÜRKİYE','B2B ihracat ve pazar geliştirme deneyimi',
    array['B2B satış','İhracat','Arapça'],12,true,true,null,null,'+90 555 000 00 00'
  )`)
  assert.equal(await scalar(db.query('select headline from professional_profiles where user_id=$1',[ids.professional])),'İhracat Satış Uzmanı')
  const professionalCompany=await scalar(user('professional',"select create_company_profile_for_current_user('Professional Co','İstanbul',null,null,null,null,null,null)"))
  assert.ok(professionalCompany)
  assert.equal(await scalar(db.query('select role from public.profiles where id=$1',[ids.professional])),'customer')
  assert.equal(await scalar(db.query('select count(*)::int from public.professional_profiles where user_id=$1',[ids.professional])),1)

  const workJob=await scalar(user('customer',`select create_job_posting_v2(
    'İhracat Satış Uzmanı','Satış','full_time','hybrid','İstanbul','TÜRKİYE',
    'Uluslararası satış ve yeni pazar geliştirme süreçlerini yönetecek ekip arkadaşı arıyoruz.',
    'B2B satış deneyimi ve iyi iletişim becerisi',current_date+30,
    array['B2B satış','İhracat','CRM'],5
  )`))
  assert.equal((await asUser(db,null,'select * from public_work_job_detail_v2($1)',[workJob])).rows.length,1)
  const fit=(await user('professional','select * from professional_job_fit($1)',[workJob])).rows[0]
  assert.equal(fit.matched_skill_count,2)
  assert.equal(fit.required_skill_count,3)
  assert.deepEqual(fit.missing_skills,['CRM'])
  assert.equal(fit.experience_ok,true)
  assert.equal(fit.location_signal,true)
  assert.equal((await user('professional','select * from job_postings where id=$1',[workJob])).rows.length,1)

  const application=await scalar(user('professional',"select submit_job_application($1,'İhracat ve Arapça deneyimimle katkı sağlayabilirim.')",[workJob]))
  assert.equal((await user('outsider','select * from job_applications where id=$1',[application])).rows.length,0)

  const employerView=(await user('customer','select * from work_job_applicant_comparison($1)',[workJob])).rows
  assert.equal(employerView.length,1)
  assert.equal(employerView[0].matched_skill_count,2)
  assert.equal(employerView[0].required_skill_count,3)
  assert.equal(employerView[0].skill_match_percent,67)
  assert.deepEqual(employerView[0].missing_skills,['CRM'])
  assert.equal(employerView[0].experience_ok,true)
  assert.equal(employerView[0].location_signal,true)
  await deny(user('outsider','select * from work_job_applicant_comparison($1)',[workJob]))

  const mine=(await user('professional','select * from my_work_applications() where application_id=$1',[application])).rows[0]
  assert.equal(mine.job_title,'İhracat Satış Uzmanı')
  assert.equal(mine.application_status,'submitted')

  await user('customer',"select set_job_application_status($1,'shortlisted')",[application])
  assert.equal(await scalar(user('professional','select status from job_applications where id=$1',[application])),'shortlisted')
  assert.equal(await scalar(db.query('select count(*)::int from job_application_events where application_id=$1',[application])),2)
  await deny(user('customer',"select set_job_application_status($1,'shortlisted')",[application]))

  await user('customer',"select set_job_posting_status($1,'closed')",[workJob])
  assert.equal((await user('professional','select * from job_postings where id=$1',[workJob])).rows.length,1)
  assert.equal((await user('outsider','select * from job_postings where id=$1',[workJob])).rows.length,0)

  await user('professional','select withdraw_job_application($1)',[application])
  assert.equal(await scalar(user('professional','select status from job_applications where id=$1',[application])),'withdrawn')
  assert.equal(await scalar(db.query('select count(*)::int from job_application_events where application_id=$1',[application])),3)
})

await test('WEONDU Akış publishes value content, links company opportunity, saves posts and preserves tenant privacy',async()=>{
  const workJob=await scalar(user('customer',`select create_job_posting_v2(
    'Dış Ticaret Uzmanı','Satış','full_time','hybrid','İstanbul','TÜRKİYE',
    'İçerikten iş fırsatına geçiş senaryosunu doğrulamak için açık pozisyon.',
    'B2B satış ve dış ticaret deneyimi',current_date+20,
    array['B2B satış','İhracat'],2
  )`))
  const companyPost=await scalar(user('customer',`select create_content_post_v3(
    'how_to',
    'İhracat teklifinde teslim süresi nasıl hesaplanır?',
    'Kapasite, tedarik süresi, kalite kontrol ve sevkiyat tamponu birlikte hesaplanmalıdır.',
    null,$1,array[]::text[],array[]::text[]
  )`,[workJob]))
  const professionalPost=await scalar(user('professional',`select create_content_post_v3(
    'insight',
    'B2B satışta ilk görüşmenin gerçek amacı',
    'İlk görüşmenin amacı ürünü anlatmak değil, karar sürecini ve gerçek ihtiyacı anlamaktır.',
    null,null,array[]::text[],array[]::text[]
  )`))

  const publicRows=(await asUser(db,null,"select * from public_content_feed(20,null,null)")).rows
  assert.ok(publicRows.some(x=>x.id===companyPost))
  assert.ok(publicRows.some(x=>x.id===professionalPost))
  assert.equal((await user('outsider','select * from content_posts where id=$1',[companyPost])).rows.length,0)

  await deny(user('professional',"select create_content_post_v3('career','Bağlantılı ilan','Profesyonel içerik şirket ilanını sahiplenemez.',null,$1,array[]::text[],array[]::text[])",[workJob]))
  assert.equal(await scalar(user('professional','select toggle_content_save($1)',[companyPost])),true)
  const saved=(await user('professional','select * from saved_content_feed(20)')).rows
  assert.equal(saved.length,1)
  assert.equal(saved[0].id,companyPost)
  assert.equal(await scalar(user('professional','select toggle_content_save($1)',[companyPost])),false)

  await user('customer','select withdraw_content_post($1)',[companyPost])
  assert.equal((await asUser(db,null,"select * from public_content_feed(20,null,null)")).rows.some(x=>x.id===companyPost),false)
  await deny(user('admin',"select create_content_post_v3('insight','Admin content','Administrators do not publish from the control role.',null,null,array[]::text[],array[]::text[])"))
})

await test('Akış exposes linked opportunity metadata and reverse related-content lookup',async()=>{
  const job=await scalar(user('customer',`select create_job_posting_v2(
    'Bölge Satış Yöneticisi','Satış','full_time','hybrid','İstanbul','TÜRKİYE',
    'Akış ile iş ilanı arasındaki çift yönlü bağlantıyı test eden ilan açıklaması.',
    'B2B satış deneyimi',current_date+20,array['B2B satış'],2
  )`))
  const post=await scalar(user('customer',`select create_market_post_v4(
    'goods_supply','Ambalaj','Avrupa için ambalaj üretim kapasitesi',
    'Akıştan fırsata bağlantı testi için yapılandırılmış ticari sunum.',
    10000,'adet','İstanbul','TÜRKİYE',current_date+30,current_date+15,
    'product','starting_from',950,'EUR',500,'adet',12,array['Almanya'],null,
    array[]::text[],array[]::text[]
  )`))
  const marketContent=await scalar(user('customer',`select create_content_post_v3(
    'how_to','Ambalaj ihracatında termin nasıl planlanır?',
    'Kapasite, kalite kontrol, paketleme ve sevkiyat tamponu birlikte planlanmalıdır.',
    $1,null,array[]::text[],array[]::text[]
  )`,[post]))
  const jobContent=await scalar(user('customer',`select create_content_post_v3(
    'career','İhracat satış ekibinde ilk 90 gün',
    'İlk doksan gün pazar, müşteri segmenti ve karar süreçlerini anlamaya ayrılmalıdır.',
    null,$1,array[]::text[],array[]::text[]
  )`,[job]))

  const feed=(await asUser(db,null,'select * from public_content_feed(100,null,null) where id=$1',[marketContent])).rows[0]
  assert.equal(feed.target_type,'market')
  assert.equal(feed.target_title,'Avrupa için ambalaj üretim kapasitesi')
  assert.equal(Number(feed.target_price),950)
  assert.equal(feed.target_currency,'EUR')
  assert.equal(feed.target_commercial_model,'starting_from')

  const reverseMarket=(await asUser(db,null,'select * from public_related_content($1,null,6)',[post])).rows
  assert.equal(reverseMarket.length,1)
  assert.equal(reverseMarket[0].id,marketContent)

  const reverseJob=(await asUser(db,null,'select * from public_related_content(null,$1,6)',[job])).rows
  assert.equal(reverseJob.length,1)
  assert.equal(reverseJob[0].id,jobContent)

  const search=(await asUser(db,null,`select * from public_content_feed(100,null,'Avrupa için ambalaj')`)).rows
  assert.ok(search.some(x=>x.id===marketContent))
})

await test('structured commercial presentations preserve pricing, minimum order and target markets',async()=>{
  const post=await scalar(user('customer',`select create_market_post_v4(
    'goods_supply','Endüstriyel Ambalaj','İhracata uygun premium ambalaj',
    'Avrupa ve Körfez pazarlarına yönelik yapılandırılmış ticari sunum.',
    10000,'adet','İstanbul','TÜRKİYE',current_date+30,current_date+15,
    'product','starting_from',1250,'USD',500,'adet',14,
    array['Almanya','BAE'], 'ISO 9001 belgesi mevcut',
    array[]::text[],array[]::text[]
  )`))
  const row=(await asUser(db,null,'select * from public_market_post_detail($1)',[post])).rows[0]
  assert.equal(row.presentation_type,'product')
  assert.equal(row.commercial_model,'starting_from')
  assert.equal(Number(row.price),1250)
  assert.equal(row.currency,'USD')
  assert.equal(Number(row.minimum_order),500)
  assert.equal(row.minimum_order_unit,'adet')
  assert.equal(row.lead_time_days,14)
  assert.deepEqual(row.target_markets,['Almanya','BAE'])
  assert.equal(row.verification_note,'ISO 9001 belgesi mevcut')

  const discovery=(await asUser(db,null,'select * from public_discovery_feed(100) where item_id=$1',[post])).rows[0]
  assert.equal(Number(discovery.price),1250)
  assert.equal(discovery.currency,'USD')
  assert.equal(discovery.presentation_type,'product')
  assert.equal(discovery.commercial_model,'starting_from')
  assert.equal(Number(discovery.minimum_order),500)
  assert.equal(discovery.minimum_order_unit,'adet')
  assert.equal(discovery.lead_time_days,14)
  assert.deepEqual(discovery.target_markets,['Almanya','BAE'])

  await deny(user('customer',`select create_market_post_v4(
    'goods_supply','Makine','Fiyatsız sabit fiyat','Bu kayıt kabul edilmemelidir.',
    1,'adet','İstanbul','TÜRKİYE',null,current_date+10,
    'product','fixed_price',null,'USD',null,null,null,
    array[]::text[],null,array[]::text[],array[]::text[]
  )`))
})

await test('multi-media presentation and Akış publishing validate ownership and preserve ordered galleries',async()=>{
  const contentPath=`${ids.professional}/content-cover.png`
  await user('professional',"insert into storage.objects(bucket_id,name,owner_id) values('content-media',$1,$2)",[contentPath,ids.professional])
  const contentPost=await scalar(user('professional',`select create_content_post_v3(
    'technology','Çoklu medya içerik testi',
    'Görsel ve dokümanların sıralı, güvenli ve yayınlanabilir biçimde tutulduğunu doğrular.',
    null,null,array[$1]::text[],array['image']::text[]
  )`,[contentPath]))
  assert.equal(await scalar(db.query('select count(*)::int from content_post_media where post_id=$1',[contentPost])),1)
  assert.equal(await scalar(db.query('select cover_media_path from content_posts where id=$1',[contentPost])),contentPath)
  const publicContent=(await asUser(db,null,"select * from public_content_feed(20,null,null) where id=$1",[contentPost])).rows[0]
  assert.equal(publicContent.media.length,1)
  assert.equal(publicContent.media[0].path,contentPath)

  const opportunityPath=`${ids.customer}/opportunity-cover.png`
  await user('customer',"insert into storage.objects(bucket_id,name,owner_id) values('opportunity-media',$1,$2)",[opportunityPath,ids.customer])
  const marketPost=await scalar(user('customer',`select create_market_post_v4(
    'goods_supply','Makine','CNC üretim kapasitesi',
    'İhracata uygun CNC üretim kapasitesi için ticari sunum.',
    1,'proje','İstanbul','TÜRKİYE',current_date+30,current_date+15,
    'product','quote',null,'USD',null,null,null,array[]::text[],null,
    array[$1]::text[],array['image']::text[]
  )`,[opportunityPath]))
  assert.equal(await scalar(db.query('select count(*)::int from market_post_media where post_id=$1',[marketPost])),1)
  const publicMarket=(await asUser(db,null,'select * from public_market_post_detail($1)',[marketPost])).rows[0]
  assert.equal(publicMarket.media.length,1)
  assert.equal(publicMarket.media[0].path,opportunityPath)

  await deny(user('outsider',`select create_market_post_v4(
    'goods_supply','Makine','Başkasının medyasını kullan',
    'Başka kullanıcıya ait depolama nesnesi bu kayda bağlanamamalıdır.',
    1,'proje','İstanbul','TÜRKİYE',current_date+30,current_date+15,
    'product','quote',null,'USD',null,null,null,array[]::text[],null,
    array[$1]::text[],array['image']::text[]
  )`,[opportunityPath]))
})

await test('column ACL prevents self-admin, reactivation, self-verification, and disabling company',async()=>{
  await deny(user('customer',"update profiles set role='admin' where id=$1",[ids.customer]))
  await deny(user('customer',"update profiles set is_active=true where id=$1",[ids.customer]))
  await deny(user('provider',"update service_providers set verification_status='verified' where id=$1",[providers.provider]))
  await deny(user('customer',"update companies set is_active=false where id=$1",[companies.customer]))
  assert.equal((await user('outsider','select * from companies where id=$1',[companies.customer])).rows.length,0)
})
await test('temporary email-session management keeps explicit platform ownership while legacy admin MFA remains isolated',async()=>{
  assert.equal(await scalar(asUser(db,ids.admin,"select platform_has_permission('users.manage')",[],'aal1')),true)
  assert.ok((await asUser(db,ids.admin,'select * from audit_logs',[],'aal1')).rows.length>=0)
  assert.equal(await scalar(asUser(db,ids.admin,'select is_admin()',[],'aal1')),false)
  assert.equal(await scalar(asUser(db,ids.admin,'select is_admin()',[],'aal2')),true)
})
await test('provider document status/pointer forgery denied; private document belongs to uploader only',async()=>{
  for(const n of ['provider','competitor']) {
    const path=`${providers[n]}/proof.pdf`
    await user(n,"insert into storage.objects(bucket_id,name,owner_id) values('provider-docs',$1,$2)",[path,ids[n]])
    await deny(user(n,"insert into provider_documents(provider_id,doc_type,storage_path,status) values($1,'Proof',$2,'approved')",[providers[n],path]))
    const doc=await scalar(user(n,"insert into provider_documents(provider_id,doc_type,storage_path) values($1,'Proof',$2) returning id",[providers[n],path]))
    await user('admin',"select admin_set_provider_document_status($1,'approved')",[doc])
    await user('admin',"select admin_set_provider_status($1,'verified')",[providers[n]])
  }
  await deny(user('provider',"insert into provider_documents(provider_id,doc_type,storage_path) values($1,'Proof',$2)",[providers.provider,`${providers.competitor}/proof.pdf`]))
  assert.equal((await user('customer',"select * from storage.objects where bucket_id='provider-docs'")).rows.length,0)
  assert.equal((await user('admin',"select * from storage.objects where bucket_id='provider-docs'")).rows.length,2)
})
await test('WEONDU Kirala keeps rental isolated and closes only after mutual transaction-room confirmation',async()=>{
  assert.equal(await scalar(db.query("select status from weondu_modules where code='rental'")),'active')
  await user('admin','select admin_set_provider_rental_enabled($1,true)',[providers.provider])
  assert.equal(await scalar(user('provider','select provider_rental_enabled($1)',[providers.provider])),true)
  const rent=await scalar(user('customer',"select create_rental_request('Test ve Ölçüm Cihazı','Fluke 435-II','Power quality analyzer',1,current_date+1,current_date+3,'İstanbul','Factory Gate','urgent')"))
  assert.equal(await scalar(db.query("select module_code from core_operations where id=$1",[rent])),'rental')
  assert.equal(await scalar(db.query('select count(*)::int from rental_matches where request_id=$1 and provider_id=$2',[rent,providers.provider])),1)
  assert.equal((await user('outsider','select * from rental_requests where id=$1',[rent])).rows.length,0)
  const offer=await scalar(user('provider','select submit_rental_offer($1,1000,5000,250,4,$2)',[rent,'Calibrated unit']))
  await deny(user('outsider','select accept_rental_offer($1)',[offer]))
  await user('customer','select accept_rental_offer($1)',[offer])
  assert.equal(await scalar(db.query('select status from rental_requests where id=$1',[rent])),'accepted')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[rent])),'open')
  await deny(user('customer','select complete_rental_request($1)',[rent]))
  await user('provider',"select set_rental_status($1,'delivered')",[rent])
  await user('provider',"select set_rental_status($1,'returned')",[rent])
  assert.equal(await scalar(db.query('select status from rental_requests where id=$1',[rent])),'returned')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[rent])),'open')
  await deny(user('customer','select complete_rental_request($1)',[rent]))
  await finishMilestones(rent)
  await user('customer','select complete_rental_request($1)',[rent])
  assert.equal(await scalar(db.query('select status from rental_requests where id=$1',[rent])),'completed')
  assert.equal(await scalar(db.query('select status from core_operations where id=$1',[rent])),'completed')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[rent])),'completed')
})

await test('WEONDU Devir requires admin publication, isolates private data, and records accepted transfer in shared core',async()=>{
  const listing=await scalar(user('customer',`select create_transfer_listing(
    'machine','CNC Dik İşleme Merkezi','Bakımlı, faal durumda endüstriyel makine',
    'Makino','V56','SN-001',2019,4200,1,'adet','working','Periyodik bakımlı',
    'offers',null,'TRY','İstanbul','Tuzla OSB','Gizli tam adres','Randevu ile giriş',
    '1200x600 tabla','30 kW','4200 kg',true,'Söküm alıcıya ait',true,current_date+1
  )`))
  assert.equal(await scalar(db.query("select module_code from core_operations where id=$1",[listing])),'transfer')
  assert.equal((await user('outsider','select * from transfer_listings where id=$1',[listing])).rows.length,0)
  assert.equal((await user('outsider','select * from transfer_listing_private where listing_id=$1',[listing])).rows.length,0)
  await deny(user('customer',"select admin_review_transfer_listing($1,'published','')",[listing]))
  await user('admin',"select admin_review_transfer_listing($1,'published','Kontrol edildi')",[listing])
  assert.equal((await user('outsider','select * from transfer_listings where id=$1',[listing])).rows.length,1)
  assert.equal((await user('outsider','select * from transfer_listing_private where listing_id=$1',[listing])).rows.length,0)
  const offer=await scalar(user('outsider',"select submit_transfer_offer($1,'offer',2500000,'TRY','Yerinde inceleme sonrası nihai teklif',true)",[listing]))
  await deny(user('outsider','select accept_transfer_offer($1)',[offer]))
  await user('customer','select accept_transfer_offer($1)',[offer])
  assert.equal(await scalar(db.query("select status from weondu_modules where code='transfer'")),'active')
  assert.equal(await scalar(db.query('select status from transfer_listings where id=$1',[listing])),'offer_accepted')
  assert.equal((await user('outsider','select * from transfer_listing_private where listing_id=$1',[listing])).rows.length,1)
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[listing])),'open')
  await deny(user('customer','select complete_transfer_listing($1)',[listing]))
  await finishMilestones(listing)
  await user('customer','select complete_transfer_listing($1)',[listing])
  assert.equal(await scalar(db.query('select status from transfer_listings where id=$1',[listing])),'completed')
  assert.equal(await scalar(db.query('select status from core_operations where id=$1',[listing])),'completed')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[listing])),'completed')
})

await test('WEONDU Fırsatlar locks accepted terms, opens İşlem Odası and requires mutual closeout',async()=>{
  const post=await scalar(user('customer',"select create_market_post_v4('goods_demand','Endüstriyel Ambalaj','5000 plastik palet aranıyor','Gıda üretim hattı için dayanıklı palet ihtiyacı',5000,'adet','İstanbul','TÜRKİYE',current_date+30,current_date+10,'procurement','quote',null,'USD',null,null,null,array[]::text[],null,array[]::text[],array[]::text[])"))
  assert.equal(await scalar(db.query("select module_code from core_operations where id=$1",[post])),'market')
  await deny(asUser(db,null,'select * from market_posts where id=$1',[post]))
  assert.equal((await asUser(db,null,'select * from public_market_post_detail($1)',[post])).rows.length,1)
  assert.equal((await asUser(db,null,'select * from public_discovery_feed(100) where item_id=$1',[post])).rows.length,1)

  const response=await scalar(user('outsider',"select submit_market_response($1,'offer',125000,'TRY',7,'Stoktan teslim')",[post]))
  await deny(user('outsider','select accept_market_response($1)',[response]))
  await user('customer','select accept_market_response($1)',[response])

  assert.equal(await scalar(db.query('select status from market_posts where id=$1',[post])),'matched')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[post])),'open')

  const accepted=(await db.query('select * from market_accepted_terms where post_id=$1',[post])).rows[0]
  assert.equal(accepted.response_id,response)
  assert.equal(accepted.source_phase,'initial')
  assert.equal(Number(accepted.amount),125000)
  assert.equal(accepted.currency,'TRY')
  assert.equal(accepted.lead_time_days,7)

  const summary=(await user('customer','select * from transaction_room_summary($1)',[post])).rows[0]
  assert.equal(Number(summary.amount_min),125000)
  assert.equal(summary.currency,'TRY')
  assert.equal(summary.lead_time_days,7)

  await deny(user('customer','select complete_market_post($1)',[post]))
  await finishMilestones(post)

  await user('customer','select complete_market_post($1)',[post])
  assert.equal(await scalar(db.query('select status from market_posts where id=$1',[post])),'completed')
  assert.equal(await scalar(db.query('select status from core_operations where id=$1',[post])),'completed')
  assert.equal(await scalar(db.query('select status from transaction_rooms where operation_id=$1',[post])),'completed')
})

await test('BAFO must resolve before acceptance and accepted snapshot uses the BAFO round',async()=>{
  const post=await scalar(user('customer',"select create_market_post_v4('goods_demand','Makine','CNC kapasitesi aranıyor','İki turlu teklif süreci için test talebi',1,'proje','Bursa','TÜRKİYE',current_date+45,current_date+20,'procurement','quote',null,'USD',null,null,null,array[]::text[],null,array[]::text[],array[]::text[])"))
  const response=await scalar(user('outsider',"select submit_market_response($1,'offer',50000,'USD',30,'İlk teklif')",[post]))

  await user('customer',"select request_market_bafo($1,current_date+5,'Son ve en iyi teklifinizi iletin')",[response])
  await deny(user('customer','select accept_market_response($1)',[response]))

  await user('outsider',"select submit_market_bafo($1,46000,'USD',24,'BAFO koşulları')",[response])
  const comparison=(await user('customer','select * from market_offer_comparison($1)',[post])).rows[0]
  assert.equal(Number(comparison.initial_amount),50000)
  assert.equal(Number(comparison.bafo_amount),46000)
  assert.equal(Number(comparison.amount_change),-4000)
  assert.equal(Number(comparison.amount_change_pct),-8)
  assert.equal(comparison.comparable_change,true)

  await user('customer','select accept_market_response($1)',[response])
  const accepted=(await db.query('select * from market_accepted_terms where post_id=$1',[post])).rows[0]
  assert.equal(accepted.source_phase,'bafo')
  assert.equal(Number(accepted.amount),46000)
  assert.equal(accepted.currency,'USD')
  assert.equal(accepted.lead_time_days,24)
  assert.equal(accepted.note,'BAFO koşulları')
})

await test('atomic request matches verified providers, preserving zero loss and tenant device integrity',async()=>{
  request=await scalar(user('customer',"select create_repair_request_v2(null,'Siemens','PLC-1','serial','PLC',null,'Power fault','normal','İstanbul',0,null,null)"))
  assert.equal(await scalar(db.query('select count(*)::int from request_matches where request_id=$1',[request])),2)
  assert.equal(Number(await scalar(db.query('select production_loss_per_hour from repair_requests where id=$1',[request]))),0)
  await deny(user('provider',"select create_repair_request_v2(null,'Siemens','PLC',null,'PLC',null,'Power fault','normal','İstanbul',0,null,null)"))
  await deny(user('customer',"insert into repair_requests(company_id,device_id,created_by,description,city) select $1,id,$2,'forged','İstanbul' from devices limit 1",[companies.outsider,ids.customer]))
  const before=await scalar(db.query('select count(*)::int from devices'))
  await deny(user('customer',"select create_repair_request_v2(null,'','PLC',null,'PLC',null,'Power fault','normal','İstanbul',0,null,null)"))
  assert.equal(await scalar(db.query('select count(*)::int from devices')),before)
})
await test('WEONDU Core keeps Servis operations shared, immutable and ready for later modules',async()=>{
  const operation=(await db.query('select id,module_code,company_id,status from core_operations where id=$1',[request])).rows[0]
  assert.equal(operation.id,request)
  assert.equal(operation.module_code,'service')
  assert.equal(operation.company_id,companies.customer)
  assert.equal((await user('customer','select * from core_operations where id=$1',[request])).rows.length,1)
  assert.equal((await user('provider','select * from core_operations where id=$1',[request])).rows.length,1)
  assert.equal((await user('outsider','select * from core_operations where id=$1',[request])).rows.length,0)
  assert.equal((await asUser(db,null,'select code from weondu_modules')).rows.length,6)
  await deny(user('customer',"update repair_requests set module_code='rental' where id=$1",[request]))
  await deny(user('provider','select metadata from provider_module_capabilities'))
  await deny(user('admin',"insert into core_operations(module_code,company_id,created_by,status) values('rental',$1,$2,'open')",[companies.customer,ids.customer]))
})
await test('anonymous API and functions are denied, including NULL-provider bypass and internal score RPC',async()=>{
  await deny(asUser(db,null,'select * from repair_requests'))
  await deny(asUser(db,null,"select set_work_performed($1,'Unauthorized work')",[request]))
  await deny(user('outsider',"select set_work_performed($1,'Unauthorized work')",[request]))
  await deny(user('customer',"select refresh_provider_score($1)",[providers.provider]))
  await deny(user('customer',"select record_terms('terms_accepted','forged',true)"))
})
await test('matched provider sees initial brief/device but no job, conversation, finance, or competitor match',async()=>{
  assert.equal((await user('provider','select * from repair_requests where id=$1',[request])).rows.length,1)
  assert.equal((await user('provider','select * from devices')).rows.length,1)
  assert.equal((await user('provider','select * from request_matches')).rows.length,1)
  assert.equal((await user('provider','select * from repair_jobs')).rows.length,0)
  await deny(user('provider',"insert into messages(request_id,sender_id,body) values($1,$2,'Premature message')",[request,ids.provider]))
  await deny(user('provider',"insert into support_cases(request_id,opened_by,subject,description) values($1,$2,'Claim','Unauthorized case')",[request,ids.provider]))
  assert.equal((await user('outsider','select * from repair_requests')).rows.length,0)
  assert.equal((await user('pending','select * from repair_requests')).rows.length,0)
})
await test('quote RPC validates range, verified provider and request state; competition is isolated',async()=>{
  await deny(user('pending',"select submit_quote($1,100,200,24,6,'')",[request]))
  await deny(user('provider',"select submit_quote($1,200,100,24,6,'')",[request]))
  quote=await scalar(user('provider',"select submit_quote($1,100,200,24,6,'Repair quote')",[request]))
  await user('competitor',"select submit_quote($1,80,180,48,3,'Other quote')",[request])
  assert.equal((await user('provider','select * from quotes where request_id=$1',[request])).rows.length,1)
  assert.equal((await user('customer','select * from quotes where request_id=$1',[request])).rows.length,2)
  await deny(user('provider',"update quotes set request_id=gen_random_uuid() where id=$1",[quote]))
})
await test('quote acceptance requires customer; one quote/job accepted and losing provider loses sensitive data',async()=>{
  await deny(user('provider','select accept_quote($1)',[quote]))
  await deny(user('outsider','select accept_quote($1)',[quote]))
  await user('customer','select accept_quote($1)',[quote])
  job=await scalar(db.query('select id from repair_jobs where request_id=$1',[request]))
  assert.equal(await scalar(db.query("select count(*)::int from quotes where request_id=$1 and status='accepted'",[request])),1)
  assert.equal((await user('competitor','select * from repair_jobs')).rows.length,0)
  assert.equal((await user('competitor','select * from repair_requests where id=$1',[request])).rows.length,0)
  await deny(user('customer','select accept_quote($1)',[quote]))
  await deny(user('provider',"select submit_quote($1,1,2,24,6,'late')",[request]))
  await deny(user('provider','select withdraw_quote($1)',[quote]))
  await deny(user('provider','select decline_match($1)',[request]))
})
await test('messages cannot spoof sender or metadata; only parties receive notifications',async()=>{
  await deny(user('competitor',"insert into messages(request_id,sender_id,body) values($1,$2,'leak')",[request,ids.competitor]))
  await deny(user('provider',"insert into messages(request_id,sender_id,body) values($1,$2,'spoof')",[request,ids.customer]))
  await deny(user('provider',"insert into messages(request_id,sender_id,body,sender_role) values($1,$2,'spoof','admin')",[request,ids.provider]))
  await user('customer',"insert into messages(request_id,sender_id,body) values($1,$2,'Please diagnose')",[request,ids.customer])
  assert.equal((await user('provider','select * from messages')).rows.length,1)
  assert.equal((await user('competitor','select * from messages')).rows.length,0)
  assert.equal((await user('competitor',"select * from notifications where type='message'")).rows.length,0)
  await deny(user('customer',"update notifications set user_id=$1",[ids.provider]))
})
await test('media validates object ownership and path; unrelated/losing provider cannot sign/delete evidence',async()=>{
  const path=`${request}/photo.png`
  await user('customer',"insert into storage.objects(bucket_id,name,owner_id) values('request-media',$1,$2)",[path,ids.customer])
  await deny(user('customer',"insert into request_media(request_id,uploaded_by,storage_path,media_type) values($1,$2,'bad/path','image')",[request,ids.customer]))
  await user('customer',"insert into request_media(request_id,uploaded_by,storage_path,media_type) values($1,$2,$3,'image')",[request,ids.customer,path])
  assert.equal((await user('competitor',"select * from storage.objects where name=$1",[path])).rows.length,0)
  assert.equal((await user('provider',"select * from storage.objects where name=$1",[path])).rows.length,1)
  await user('customer','delete from storage.objects where name=$1',[path])
  assert.equal(await scalar(db.query('select count(*)::int from storage.objects where name=$1',[path])),1)
  assert.equal(await scalar(user('customer',"select storage_parent('garbage/name')")),null)
})
await test('final price cannot be skipped, NULLed, or approved by admin/provider; stale revision rejected',async()=>{
  await deny(user('provider',"select set_repair_status($1,'repairing')",[request]))
  await deny(user('customer',"select set_repair_status($1,'diagnosis')",[request]))
  await user('provider',"select set_repair_status($1,'diagnosis')",[request])
  await deny(user('outsider',"select submit_diagnosis_and_final_price($1,'Failure found',150)",[request]))
  await deny(user('provider',"select submit_diagnosis_and_final_price($1,'Failure found',null)",[request]))
  await user('provider',"select submit_diagnosis_and_final_price($1,'Failure found',150.25)",[request])
  let j=(await db.query('select * from repair_jobs where id=$1',[job])).rows[0]
  await deny(user('admin','select approve_final_repair_price($1,$2,$3)',[request,j.final_price,j.final_price_submitted_at]))
  await deny(user('provider','select approve_final_repair_price($1,$2,$3)',[request,j.final_price,j.final_price_submitted_at]))
  await deny(user('customer','select approve_final_repair_price($1,1,$2)',[request,j.final_price_submitted_at]))
  await user('customer',"select reject_final_repair_price($1,'Please review the scope')",[request])
  await user('provider',"select submit_diagnosis_and_final_price($1,'Reviewed diagnosis',150.25)",[request])
  await deny(user('customer','select approve_final_repair_price($1,$2,$3)',[request,j.final_price,j.final_price_submitted_at]))
  j=(await db.query('select * from repair_jobs where id=$1',[job])).rows[0]
  await user('customer','select approve_final_repair_price($1,$2,$3)',[request,j.final_price,j.final_price_submitted_at])
  assert.equal(await scalar(db.query('select customer_approved_by from repair_jobs where id=$1',[job])),ids.customer)
})
await test('repair/test state machine rejects premature reports/work; latest fail blocks old pass and return transit',async()=>{
  await deny(user('provider',"select add_test_report($1,'pass',10,'Good result')",[request]))
  await deny(user('provider',"select set_repair_status($1,'testing')",[request]))
  await user('provider',"select set_work_performed($1,'Capacitor replaced')",[request])
  await user('provider',"select set_repair_status($1,'testing')",[request])
  await user('provider',"select add_test_report($1,'pass',10,'Good result')",[request])
  await user('provider',"select add_test_report($1,'fail',10,'Fault recurred')",[request])
  await deny(user('provider',"select add_test_report($1,'pass',10,'Unfounded pass without rework')",[request]))
  await deny(user('provider',"select set_repair_status($1,'completed')",[request]))
  await deny(user('provider',"select set_repair_status($1,'return_transit')",[request]))
  await deny(user('provider',"select set_work_performed($1,'Rewrite evidence')",[request]))
  await user('provider',"select set_repair_status($1,'repairing')",[request])
  await user('provider',"select set_work_performed($1,'Reworked component after failed test')",[request])
  await user('provider',"select set_repair_status($1,'testing')",[request])
  await deny(user('provider',"select set_repair_status($1,'completed')",[request]))
  latestReport=await scalar(user('provider',"select add_test_report($1,'conditional',15,'Derating required')",[request]))
  await deny(user('provider',"select set_repair_status($1,'completed')",[request]))
})
await test('conditional test requires exact customer acceptance; closeout creates warranty once',async()=>{
  await deny(user('provider','select approve_conditional_test($1,$2)',[request,latestReport]))
  await user('customer','select approve_conditional_test($1,$2)',[request,latestReport])
  await user('provider',"select set_repair_status($1,'return_transit')",[request])
  await finishMilestones(request)
  await user('provider',"select set_repair_status($1,'completed')",[request])
  warranty=await scalar(db.query('select id from warranties where job_id=$1',[job]))
  assert.equal(await scalar(db.query('select count(*)::int from warranties where job_id=$1',[job])),1)
  await deny(user('provider',"select set_repair_status($1,'completed')",[request]))
  await deny(user('provider',"select add_test_report($1,'fail',10,'late edit')",[request]))
})
await test('rating cannot select unrelated provider; real completed customer score is used',async()=>{
  await deny(user('customer',"insert into provider_ratings(request_id,provider_id,created_by,score) values($1,$2,$3,1)",[request,providers.competitor,ids.customer]))
  await user('customer',"insert into provider_ratings(request_id,provider_id,created_by,score,comment) values($1,$2,$3,5,'Good')",[request,providers.provider,ids.customer])
  assert.equal(Number(await scalar(db.query('select platform_score from service_providers where id=$1',[providers.provider]))),100)
})
await test('warranty claim is isolated, cannot duplicate/expire, and admin closes it with audit evidence',async()=>{
  await deny(user('outsider',"select open_warranty_claim($1,'Recurring failure')",[warranty]))
  const c=await scalar(user('customer',"select open_warranty_claim($1,'Recurring failure')",[warranty]))
  await deny(user('customer',"select open_warranty_claim($1,'Duplicate claim')",[warranty]))
  await deny(user('provider',"select admin_update_case($1,'resolved','Repair done and verified')",[c]))
  await deny(user('admin',"select admin_update_case($1,'closed','')",[c]))
  await user('admin',"select admin_update_case($1,'resolved','Repair done and verified by both parties')",[c])
  assert.equal(await scalar(db.query('select status from warranties where id=$1',[warranty])),'active')
  assert.equal(await scalar(db.query('select status from repair_requests where id=$1',[request])),'completed')
  await db.query("update warranties set ends_on=current_date-1,starts_on=current_date-10 where id=$1",[warranty])
  await deny(user('customer',"select open_warranty_claim($1,'Expired failure')",[warranty]))
})
await test('manual finance requires approved exact price; no duplicate transaction; nonadmin denied',async()=>{
  await deny(user('provider',"select admin_record_manual_transaction($1,150.25,10,'paid')",[request]))
  await deny(user('admin',"select admin_record_manual_transaction($1,100,10,'paid')",[request]))
  await user('admin',"select admin_record_manual_transaction($1,150.25,10,'paid')",[request])
  await user('admin',"select admin_record_manual_transaction($1,150.25,10,'refunded')",[request])
  assert.equal(await scalar(db.query('select count(*)::int from transactions where request_id=$1',[request])),1)
  assert.equal(await scalar(db.query('select operation_id from transactions where request_id=$1',[request])),request)
  assert.equal((await user('competitor','select * from transactions')).rows.length,0)
})
await test('suspension invalidates existing JWT database access and RPC; admin reactivation restores it',async()=>{
  await user('admin','select admin_set_user_active($1,false)',[ids.provider])
  assert.equal((await user('provider','select * from repair_requests')).rows.length,0)
  await deny(user('provider',"select set_work_performed($1,'Suspended attempt')",[request]))
  await user('admin','select admin_set_user_active($1,true)',[ids.provider])
  assert.equal((await user('provider','select * from repair_requests')).rows.length,1)
  await user('admin',"select admin_set_provider_status($1,'suspended')",[providers.provider])
  assert.equal((await user('provider','select * from repair_requests')).rows.length,0)
  await user('admin',"select admin_set_provider_status($1,'verified')",[providers.provider])
  await deny(user('admin','select admin_set_user_active($1,false)',[ids.admin]))
  await deny(user('customer','select admin_set_user_active($1,false)',[ids.admin]))
})
await test('cancel/withdraw/decline close quoting; no acceptance of withdrawn quote',async()=>{
  const r=await scalar(user('customer',"select create_repair_request_v2(null,'Siemens','PLC',null,'PLC',null,'Other failure','normal','İstanbul',null,null,null)"))
  const q=await scalar(user('provider',"select submit_quote($1,100,200,24,6,'')",[r]))
  await user('provider','select withdraw_quote($1)',[q])
  await deny(user('customer','select accept_quote($1)',[q]))
  await deny(user('provider',"select submit_quote($1,100,200,24,6,'')",[r]))
  await user('competitor','select decline_match($1)',[r])
  await user('customer','select cancel_request($1)',[r])
  await deny(user('customer','select match_request_to_providers($1)',[r]))
  assert.equal(await scalar(db.query('select status from repair_requests where id=$1',[r])),'cancelled')
})
await test('audit/history/notifications are immutable to clients and readable only in authorized scope',async()=>{
  assert.ok(await scalar(db.query('select count(*)::int from audit_logs'))>0)
  assert.ok(await scalar(db.query('select count(*)::int from job_status_history where request_id=$1',[request]))>6)
  await deny(user('customer',"insert into audit_logs(actor_id,action,entity_type) values($1,'forge','x')",[ids.customer]))
  await deny(user('customer',"select setval('audit_logs_id_seq',1)"))
  assert.equal((await user('customer','select * from audit_logs')).rows.length,0)
  assert.equal((await user('competitor','select * from job_status_history where request_id=$1',[request])).rows.length,0)
})
await test('account settings are atomic and provider public name follows its own company',async()=>{
  const before=await scalar(db.query('select full_name from profiles where id=$1',[ids.customer]))
  await deny(user('customer',"select update_account_settings_v2('Changed Name','',null,'','İstanbul',null,null,'','')"))
  assert.equal(await scalar(db.query('select full_name from profiles where id=$1',[ids.customer])),before)
  await user('provider',"select update_account_settings_v2('Provider Name','',null,'Updated Provider','İstanbul',null,null,'','')")
  assert.equal(await scalar(db.query('select public_name from service_providers where id=$1',[providers.provider])),'Updated Provider')
})
await test('OCR quota is enforced in the database; suspended accounts and providers cannot consume it',async()=>{
  for(let i=0;i<10;i++)assert.equal(await scalar(user('customer','select consume_ai_scan()')),true)
  assert.equal(await scalar(user('customer','select consume_ai_scan()')),false)
  await deny(user('provider','select consume_ai_scan()'))
  await deny(user('customer','select * from ai_scan_limits'))
})
await test('expired/rejected verification evidence blocks new matching and quotes',async()=>{
 const doc=await scalar(db.query('select id from provider_documents where provider_id=$1',[providers.provider]))
 await user('admin',"select admin_set_provider_document_status($1,'approved',current_date-1)",[doc])
 assert.equal(await scalar(user('provider','select provider_is_eligible($1)',[providers.provider])),false)
 const r=await scalar(user('customer',"select create_repair_request_v2(null,'Siemens','PLC',null,'PLC',null,'Another failure','normal','İstanbul',null,null,null)"))
 assert.equal(await scalar(db.query('select count(*)::int from request_matches where request_id=$1 and provider_id=$2',[r,providers.provider])),0)
 await deny(user('provider',"select submit_quote($1,100,200,24,6,'')",[r]))
})
await db.close()
