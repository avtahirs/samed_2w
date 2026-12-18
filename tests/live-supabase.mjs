/** REAL GoTrue + PostgREST + Storage integration test. Refuses to run without explicit disposable-project settings. */
import {createClient} from '@supabase/supabase-js'
import assert from 'node:assert/strict'
import {totp} from './helpers/totp.mjs'
import {writeFile} from 'node:fs/promises'
const env=process.env
if(env.E2E_ALLOW_WRITE!=='true')throw Error('Disposable staging only: E2E_ALLOW_WRITE=true required')
for(const key of ['E2E_SUPABASE_URL','E2E_SUPABASE_KEY','E2E_SUPABASE_SERVICE_KEY'])if(!env[key])throw Error(`${key} required`)
const options={auth:{persistSession:false,autoRefreshToken:false}}
const root=createClient(env.E2E_SUPABASE_URL,env.E2E_SUPABASE_SERVICE_KEY,options)
const runId=crypto.randomUUID(),password=`Audit!${crypto.randomUUID()}`, users={}, clients={}, paths=[],companies=[]
const results=[]
const ok=async(p,label)=>{const r=await p;if(r.error)throw Error(`${label}: ${r.error.message}`);results.push(label);return r.data}
const denied=async(p,label)=>{const r=await p;assert.ok(r.error,`${label} unexpectedly allowed`);results.push(label)}
const rpc=(role,name,args)=>clients[role].rpc(name,args)
try{
 for(const [name,role] of [['customer','customer'],['outsider','customer'],['provider','provider'],['competitor','provider'],['professional','professional'],['admin','customer']]){
  const email=`weondu-servis-audit-${name}-${runId}@example.test`
  const data=await ok(root.auth.admin.createUser({email,password,email_confirm:true,user_metadata:{role,full_name:`Audit ${name}`,terms_version:'2026-10-01',privacy_version:'2026-10-01',provider_terms_version:'2026-10-01'}}),`create ${name}`)
  users[name]=data.user.id
  clients[name]=createClient(env.E2E_SUPABASE_URL,env.E2E_SUPABASE_KEY,options)
  await ok(clients[name].auth.signInWithPassword({email,password}),`real login ${name}`)
  if(name!=='admin'&&name!=='professional')companies.push(await ok(rpc(name,'create_company_profile_for_current_user',{
    p_name:`Audit ${name} ${runId}`,p_city:'İstanbul',p_sector:null,p_website:null,p_tax:null,p_address:null,p_job_title:null,p_phone:null
  }),`onboard ${name}`))
  if(name==='professional')await ok(rpc(name,'upsert_professional_profile',{
    p_headline:'Audit Profesyonel',p_city:'İstanbul',p_country:'TÜRKİYE',
    p_summary:'Disposable staging Work akışı için profesyonel profil.',
    p_skills:['B2B satış','İhracat'],p_experience_years:6,p_open_to_work:true,p_remote_ok:true,
    p_portfolio_url:null,p_linkedin_url:null,p_phone:null
  }),'professional profile')
 }
 await ok(root.from('profiles').update({role:'admin'}).eq('id',users.admin),'bootstrap disposable admin')
 const factor=await ok(clients.admin.auth.mfa.enroll({factorType:'totp',friendlyName:'Disposable Audit'}),'enroll real admin MFA')
 await ok(clients.admin.auth.mfa.challengeAndVerify({factorId:factor.id,code:totp(factor.totp.secret)}),'verify real admin MFA AAL2')
 const providers={}
 for(const name of ['provider','competitor']){
  const memberships=await ok(clients[name].from('company_members').select('company_id').eq('user_id',users[name]).single(),`membership ${name}`)
  providers[name]=(await ok(clients[name].from('service_providers').select('id').eq('company_id',memberships.company_id).single(),`provider ${name}`)).id
  // Unique brand ensures the test does not match unrelated staging providers.
  await ok(clients[name].from('service_providers').update({brands:[runId],device_categories:['PLC']}).eq('id',providers[name]),`capabilities ${name}`)
  const path=`${providers[name]}/${runId}.pdf`;paths.push(['provider-docs',path])
  await ok(clients[name].storage.from('provider-docs').upload(path,new Blob(['%PDF-1.7\nAudit fixture\n'],{type:'application/pdf'})),`real document upload ${name}`)
  const doc=await ok(clients[name].from('provider_documents').insert({provider_id:providers[name],doc_type:'Audit proof',storage_path:path}).select('id').single(),`document row ${name}`)
  await ok(rpc('admin','admin_set_provider_document_status',{p_document:doc.id,p_status:'approved'}),`approve document ${name}`)
  await ok(rpc('admin','admin_set_provider_status',{p_provider:providers[name],p_status:'verified'}),`verify ${name}`)
 }
 await denied(clients.customer.from('profiles').update({role:'admin'}).eq('id',users.customer),'deny role escalation')

 // WEONDU Kirala: real offer acceptance -> Transaction Room -> delivery/return -> mutual closeout.
 await ok(rpc('admin','admin_set_provider_rental_enabled',{p_provider:providers.provider,p_enabled:true}),'enable provider rental')
 const rental=await ok(rpc('customer','create_rental_request',{
   p_category:'Test ve Ölçüm Cihazı',p_item_name:'Audit Power Analyzer',p_specifications:'Disposable staging Kirala akışı',
   p_quantity:1,p_starts_on:new Date(Date.now()+86400000).toISOString().slice(0,10),
   p_ends_on:new Date(Date.now()+3*86400000).toISOString().slice(0,10),
   p_city:'İstanbul',p_delivery_address:'Audit Factory Gate',p_urgency:'urgent'
 }),'create rental request')
 const rentalOffer=await ok(rpc('provider','submit_rental_offer',{
   p_request:rental,p_daily_rate:1000,p_deposit:5000,p_delivery_fee:250,p_delivery_hours:4,p_notes:'Disposable staging rental offer'
 }),'submit rental offer')
 await denied(rpc('outsider','accept_rental_offer',{p_offer:rentalOffer}),'deny unrelated rental acceptance')
 await ok(rpc('customer','accept_rental_offer',{p_offer:rentalOffer}),'accept rental offer')
 let rentalRoom=await ok(clients.customer.from('transaction_rooms').select('status').eq('operation_id',rental).single(),'rental transaction room')
 assert.equal(rentalRoom.status,'open')
 await denied(rpc('customer','complete_rental_request',{p_request:rental}),'deny rental premature closeout')
 await ok(rpc('provider','set_rental_status',{p_request:rental,p_status:'delivered'}),'rental delivered')
 await ok(rpc('provider','set_rental_status',{p_request:rental,p_status:'returned'}),'rental returned')
 rentalRoom=await ok(clients.customer.from('transaction_rooms').select('status').eq('operation_id',rental).single(),'rental room remains open after return')
 assert.equal(rentalRoom.status,'open')
 for(const step of ['documents_ready','delivery_or_work','completion_ready']){
   await ok(rpc('customer','confirm_transaction_room_step',{p_operation:rental,p_step:step}),`rental owner confirms ${step}`)
   await denied(rpc('customer','complete_rental_request',{p_request:rental}),`deny rental closeout before counterparty ${step}`)
   await ok(rpc('provider','confirm_transaction_room_step',{p_operation:rental,p_step:step}),`rental provider confirms ${step}`)
 }
 await ok(rpc('customer','complete_rental_request',{p_request:rental}),'complete rental transaction')
 const rentalClosed=await ok(clients.customer.from('rental_requests').select('status').eq('id',rental).single(),'rental completed status')
 assert.equal(rentalClosed.status,'completed')

 // WEONDU Devir: admin publication -> offer -> Transaction Room -> mutual closeout.
 const transfer=await ok(rpc('customer','create_transfer_listing',{
   p_category:'machine',p_title:'Audit CNC Dik İşleme Merkezi',p_description:'Disposable staging Devir işlem akışı için test kaydı',
   p_brand:'Audit',p_model:'V56',p_serial:`AUDIT-${runId}`,p_year:2019,p_operating_hours:4200,
   p_quantity:1,p_unit:'adet',p_condition:'working',p_condition_notes:'Disposable staging kaydı',
   p_sale_mode:'offers',p_asking_price:null,p_currency:'TRY',p_city:'İstanbul',p_location_summary:'Tuzla OSB',
   p_exact_address:'Disposable staging exact address',p_contact_note:'Randevu ile',
   p_capacity:'1200x600 tabla',p_power:'30 kW',p_dimensions_weight:'4200 kg',
   p_dismantling_required:true,p_loading_responsibility:'Alıcı',p_inspection_available:true,p_available_from:null
 }),'create transfer listing')
 await ok(rpc('admin','admin_review_transfer_listing',{p_listing:transfer,p_status:'published',p_note:'Disposable staging review'}),'publish transfer listing')
 const transferOffer=await ok(rpc('outsider','submit_transfer_offer',{
   p_listing:transfer,p_kind:'offer',p_amount:2500000,p_currency:'TRY',p_note:'Disposable staging transfer offer',p_inspection:true
 }),'submit transfer offer')
 await denied(rpc('outsider','accept_transfer_offer',{p_offer:transferOffer}),'deny buyer transfer acceptance')
 await ok(rpc('customer','accept_transfer_offer',{p_offer:transferOffer}),'accept transfer offer')
 let transferRoom=await ok(clients.customer.from('transaction_rooms').select('status').eq('operation_id',transfer).single(),'transfer transaction room')
 assert.equal(transferRoom.status,'open')
 await denied(rpc('customer','complete_transfer_listing',{p_listing:transfer}),'deny transfer premature closeout')
 for(const step of ['documents_ready','delivery_or_work','completion_ready']){
   await ok(rpc('customer','confirm_transaction_room_step',{p_operation:transfer,p_step:step}),`transfer seller confirms ${step}`)
   await denied(rpc('customer','complete_transfer_listing',{p_listing:transfer}),`deny transfer closeout before buyer ${step}`)
   await ok(rpc('outsider','confirm_transaction_room_step',{p_operation:transfer,p_step:step}),`transfer buyer confirms ${step}`)
 }
 await ok(rpc('customer','complete_transfer_listing',{p_listing:transfer}),'complete transfer transaction')
 const transferClosed=await ok(clients.customer.from('transfer_listings').select('status').eq('id',transfer).single(),'transfer completed status')
 assert.equal(transferClosed.status,'completed')

 // WEONDU Work: real GoTrue + PostgREST role, profile, job, application and employer review.
 const workJob=await ok(rpc('customer','create_job_posting_v2',{
   p_title:'Audit İhracat Uzmanı',p_category:'Satış',p_employment_type:'full_time',p_workplace_type:'hybrid',
   p_city:'İstanbul',p_country:'TÜRKİYE',
   p_description:'Disposable staging Work iş akışı doğrulama ilanı.',
   p_requirements:'B2B satış ve ihracat deneyimi',p_application_deadline:null,
   p_required_skills:['B2B satış','İhracat'],p_minimum_experience_years:3
 }),'create Work job')
 const workPublic=await ok(clients.outsider.rpc('public_work_job_detail_v2',{p_id:workJob}),'public Work job detail')
 assert.equal(workPublic.length,1)
 const workApplication=await ok(rpc('professional','submit_job_application',{p_job:workJob,p_cover_note:'Disposable staging başvurusu.'}),'submit Work application')
 const employerApplicants=await ok(rpc('customer','work_job_applicant_comparison',{p_job:workJob}),'employer applicant comparison')
 assert.equal(employerApplicants.length,1)
 assert.equal(employerApplicants[0].application_id,workApplication)
 await ok(rpc('customer','set_job_application_status',{p_application:workApplication,p_status:'shortlisted'}),'shortlist Work application')

 // WEONDU Business: structured opportunity -> response -> accepted snapshot -> Transaction Room.
 const marketPost=await ok(rpc('customer','create_market_post_v4',{
   p_kind:'goods_demand',p_category:'Endüstriyel Ambalaj',p_title:'Audit ambalaj talebi',
   p_description:'Disposable staging Business teklif ve işlem odası doğrulama kaydı.',
   p_quantity:1000,p_unit:'adet',p_city:'İstanbul',p_country:'TÜRKİYE',
   p_delivery_date:null,p_offer_deadline:null,p_presentation_type:'procurement',p_commercial_model:'quote',
   p_price:null,p_currency:'USD',p_minimum_order:null,p_minimum_order_unit:null,p_lead_time_days:null,
   p_target_markets:[],p_verification_note:null,p_media_paths:[],p_media_types:[]
 }),'create Business opportunity')
 const marketResponse=await ok(rpc('outsider','submit_market_response',{
   p_post:marketPost,p_response_kind:'offer',p_amount:1250,p_currency:'USD',p_lead_time_days:14,p_note:'Disposable staging teklif'
 }),'submit Business offer')
 await ok(rpc('customer','accept_market_response',{p_response:marketResponse}),'accept Business offer')
 const acceptedTerms=await ok(clients.customer.from('market_accepted_terms').select('amount,currency,lead_time_days').eq('post_id',marketPost).single(),'accepted Business terms')
 assert.equal(Number(acceptedTerms.amount),1250)
 assert.equal(acceptedTerms.currency,'USD')
 const room=await ok(clients.customer.from('transaction_rooms').select('status').eq('operation_id',marketPost).single(),'Business transaction room')
 assert.equal(room.status,'open')

 const request=await ok(rpc('customer','create_repair_request_v2',{
   p_device:null,p_brand:runId,p_model:'Audit PLC',p_serial:null,p_category:'PLC',p_error:null,
   p_description:'Disposable audit failure',p_urgency:'normal',p_city:'İstanbul',p_loss:0,
   p_pickup_address:null,p_desired_hours:null
 }),'create request')
 const unrelated=await ok(clients.outsider.from('repair_requests').select('id').eq('id',request),'outsider read query');assert.equal(unrelated.length,0)
 const quote=await ok(rpc('provider','submit_quote',{p_request:request,p_min:100,p_max:200,p_hours:24,p_warranty:6,p_notes:'Audit quote'}),'provider quote')
 const other=await ok(rpc('competitor','submit_quote',{p_request:request,p_min:90,p_max:180,p_hours:48,p_warranty:3,p_notes:'Other quote'}),'competitor quote')
 const competing=await Promise.all([rpc('customer','accept_quote',{p_quote_id:quote}),rpc('customer','accept_quote',{p_quote_id:other})])
 assert.equal(competing.filter(x=>!x.error).length,1,'concurrent acceptance must choose exactly one');results.push('real concurrent acceptance: exactly one winner')
 const requestRow=await ok(clients.customer.from('repair_requests').select('*').eq('id',request).single(),'accepted request')
 const chosen=requestRow.accepted_provider_id===providers.provider?'provider':'competitor',loser=chosen==='provider'?'competitor':'provider'
 await denied(clients[loser].from('messages').insert({request_id:request,sender_id:users[loser],body:'Leak attempt'}),'deny losing provider message')
 await ok(clients.customer.from('messages').insert({request_id:request,sender_id:users.customer,body:'Real client message'}),'customer message')
 const file=`${request}/${runId}.pdf`;paths.push(['request-media',file])
 await ok(clients.customer.storage.from('request-media').upload(file,new Blob(['%PDF-1.7\nRequest fixture\n'],{type:'application/pdf'})),'real request media upload')
 await ok(clients.customer.from('request_media').insert({request_id:request,uploaded_by:users.customer,storage_path:file,media_type:'document'}),'media metadata')
 await ok(clients[chosen].storage.from('request-media').createSignedUrl(file,120),'authorized signed URL')
 await denied(clients[loser].storage.from('request-media').createSignedUrl(file,120),'deny losing signed URL')
 await ok(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'diagnosis'}),'diagnosis stage')
 await ok(rpc(chosen,'submit_diagnosis_and_final_price',{p_request:request,p_diagnosis:'Confirmed audit fault',p_final_price:150.25}),'final price')
 let job=await ok(clients.customer.from('repair_jobs').select('*').eq('request_id',request).single(),'job read')
 await denied(rpc('admin','approve_final_repair_price',{p_request:request,p_expected_price:150.25,p_expected_revision:job.final_price_submitted_at}),'deny admin consent substitute')
 await ok(rpc('customer','approve_final_repair_price',{p_request:request,p_expected_price:150.25,p_expected_revision:job.final_price_submitted_at}),'exact final approval')
 await ok(rpc(chosen,'set_work_performed',{p_request:request,p_work:'Audit component replaced'}),'work record')
 await ok(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'testing'}),'testing')
 await ok(rpc(chosen,'add_test_report',{p_request:request,p_result:'pass',p_minutes:15,p_details:'Test under normal load passed'}),'pass report')
 await ok(rpc(chosen,'add_test_report',{p_request:request,p_result:'fail',p_minutes:15,p_details:'Fault reproduced on retest'}),'fail report')
 await denied(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'completed'}),'last fail blocks closeout')
 await denied(rpc(chosen,'add_test_report',{p_request:request,p_result:'pass',p_minutes:20,p_details:'Unfounded pass without rework'}),'failed test requires repair revision')
 await ok(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'repairing'}),'return to repair after failed test')
 await ok(rpc(chosen,'set_work_performed',{p_request:request,p_work:'Audit component reworked after failed test'}),'rework record')
 await ok(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'testing'}),'retesting')
 await ok(rpc(chosen,'add_test_report',{p_request:request,p_result:'pass',p_minutes:20,p_details:'Final retest passed'}),'latest passing report')
 await ok(rpc(chosen,'set_repair_status',{p_request_id:request,p_status:'completed'}),'complete')
 const warranty=await ok(clients.customer.from('warranties').select('id').eq('job_id',job.id).single(),'automatic warranty')
 const support=await ok(rpc('customer','open_warranty_claim',{p_warranty:warranty.id,p_description:'Audit recurrence after repair'}),'warranty claim')
 await ok(rpc('admin','admin_update_case',{p_case:support,p_status:'resolved',p_resolution:'Audit claim reviewed and resolved'}),'warranty resolution')
 await ok(rpc('admin','admin_record_manual_transaction',{p_request:request,p_gross:150.25,p_fee:10,p_status:'paid'}),'manual finance')
 await ok(rpc('admin','admin_set_user_active',{p_user:users[chosen],p_active:false}),'suspend provider')
 const after=await ok(clients[chosen].from('repair_requests').select('id').eq('id',request),'existing JWT after suspension');assert.equal(after.length,0)
 await ok(rpc('admin','admin_set_user_active',{p_user:users[chosen],p_active:true}),'reactivate')
 // Exercise real password change and logout without requesting SMTP delivery.
 await ok(clients.outsider.auth.updateUser({password:`Changed!${crypto.randomUUID()}`}), 'real password update')
 await ok(clients.outsider.auth.signOut({scope:'global'}),'real logout')
 await writeFile('docs/evidence/live-supabase.json',JSON.stringify({runId,time:new Date().toISOString(),results},null,2)+'\n')
 console.log(`${results.length} REAL Supabase checks passed`)
}finally{
 // Restrict cleanup to IDs created by this invocation; failures must be reviewed, never blanket-delete.
 // A request FK intentionally prevents deleting its company while retaining commercial evidence.
 for(const [bucket,path] of paths) {const r=await root.storage.from(bucket).remove([path]);if(r.error)console.error('Fixture object cleanup failed',bucket)}
 // Preserve transactional rows for inspectable evidence. Do not delete auth profiles (FK-protected audit evidence).
 // Sign out sessions and deactivate fixture profiles instead; an operator can purge the disposable project.
 for(const [name,id] of Object.entries(users)){
  await clients[name]?.auth.signOut({scope:'global'})
  const r=await root.from('profiles').update({is_active:false}).eq('id',id)
  if(r.error)console.error('Fixture deactivation failed',name)
 }
 console.log(`Disposable fixtures tagged ${runId}; profiles deactivated. Reset disposable project after review.`)
}
