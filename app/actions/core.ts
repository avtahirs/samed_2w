'use server'
import { revalidatePath } from 'next/cache'
import { redirect } from 'next/navigation'
import { z } from 'zod'
import { requireRole, requireUser } from '@/lib/auth'
import {requirePlatformAdmin,requirePlatformOwnerUnlocked,requireRoleOrPlatformPermission} from '@/lib/platform-admin'
import { validatedStoredFile, validatedStoredMedia } from '@/lib/security'
import { runAction, type ActionResult } from '@/lib/action-errors'
import { enforceUserTextModeration } from '@/lib/moderation'


function criticalOperationKey(formData:FormData){
  const raw=String(formData.get('operation_key')||'').trim()
  return raw.length>=16&&raw.length<=120?raw:crypto.randomUUID()
}

export async function completeOnboarding(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user, profile } = await requireUser()
  const companyName = z.string().min(2).max(200).parse(formData.get('company_name'))
  const city = z.string().min(2).max(100).parse(formData.get('city'))
  const sector = z.string().max(160).parse(formData.get('sector')||'')
  const website = z.string().max(300).parse(formData.get('website')||'')
  const tax = z.string().max(30).parse(formData.get('tax_number')||'')
  const address = z.string().max(500).parse(formData.get('address')||'')
  const jobTitle = z.string().max(120).parse(formData.get('job_title')||'')
  const phone = z.string().max(40).parse(formData.get('phone')||'')
  const { error } = await supabase.rpc('create_company_profile_for_current_user', {
    p_name:companyName,p_city:city,p_sector:sector,p_website:website,p_tax:tax,
    p_address:address,p_job_title:jobTitle,p_phone:phone
  })
  if (error) throw error
  redirect('/dashboard')
  })
}

export async function markNotificationRead(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user } = await requireUser()
  const id = z.string().uuid().parse(formData.get('id'))
  const {error}=await supabase.from('notifications').update({read_at:new Date().toISOString()}).eq('id',id).eq('user_id',user.id)
  if(error) throw error
  revalidatePath('/notifications')
  })
}

export async function adminUpsertTradeDataSource(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('trade.manage')
    const code=z.string().min(2).max(50).regex(/^[a-z0-9_]+$/).parse(formData.get('code'))
    const name=z.string().min(2).max(120).parse(formData.get('name'))
    const sourceType=z.enum(['manual','licensed_api','public_registry','partner']).parse(formData.get('source_type'))
    const status=z.enum(['planned','active','paused','retired']).parse(formData.get('status'))
    const notes=z.string().max(2000).parse(formData.get('notes')||'')
    const {error}=await supabase.rpc('admin_upsert_trade_data_source',{
      p_code:code,p_name:name,p_source_type:sourceType,p_status:status,p_notes:notes
    })
    if(error)throw error
    revalidatePath('/admin/ticaret-verisi')
  })
}

export async function adminUpsertCompanyTradeSignal(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('trade.manage')
    const signalRaw=String(formData.get('signal_id')||'').trim()
    const signal=signalRaw?z.string().uuid().parse(signalRaw):null
    const company=z.string().uuid().parse(formData.get('company_id'))
    const sourceCode=z.string().min(2).max(50).parse(formData.get('source_code'))
    const hsCode=z.string().max(20).parse(formData.get('hs_code')||'')
    const direction=z.enum(['export','import','both']).parse(formData.get('direction'))
    const partnerCountry=z.string().max(100).parse(formData.get('partner_country')||'')
    const signalType=z.enum(['shipment_activity','market_presence','buyer_supplier_relation','customs_record','registry_record','other']).parse(formData.get('signal_type'))
    const strength=z.coerce.number().int().min(1).max(100).parse(formData.get('signal_strength')||50)
    const evidence=z.string().min(5).max(2000).parse(formData.get('evidence_summary'))
    const reference=z.string().max(500).parse(formData.get('source_reference')||'')
    const periodStart=String(formData.get('period_start')||'').trim()||null
    const periodEnd=String(formData.get('period_end')||'').trim()||null
    const observedRaw=String(formData.get('observed_at')||'').trim()
    const observedAt=observedRaw?new Date(observedRaw).toISOString():null
    const expiresRaw=String(formData.get('expires_at')||'').trim()
    const expiresAt=expiresRaw?new Date(expiresRaw).toISOString():null
    const status=z.enum(['pending','verified','expired','rejected']).parse(formData.get('status')||'verified')
    const {error}=await supabase.rpc('admin_upsert_company_trade_signal',{
      p_signal:signal,p_company:company,p_source_code:sourceCode,p_hs_code:hsCode,p_direction:direction,
      p_partner_country:partnerCountry,p_signal_type:signalType,p_signal_strength:strength,
      p_evidence_summary:evidence,p_source_reference:reference,p_period_start:periodStart,p_period_end:periodEnd,
      p_observed_at:observedAt,p_expires_at:expiresAt,p_status:status
    })
    if(error)throw error
    revalidatePath('/admin/ticaret-verisi')
    revalidatePath('/firsatlar')
  })
}

export async function adminUpsertCompanyComplianceCheck(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('compliance.manage')
    const checkRaw=String(formData.get('check_id')||'').trim()
    const check=checkRaw?z.string().uuid().parse(checkRaw):null
    const company=z.string().uuid().parse(formData.get('company_id'))
    const checkType=z.enum([
      'kyb_registration','sanctions_screening','beneficial_owner','signatory_authority',
      'tax_registry','adverse_media','bank_account','other'
    ]).parse(formData.get('check_type'))
    const status=z.enum(['clear','review','blocked','expired']).parse(formData.get('status'))
    const sourceMode=z.enum(['manual','internal','public_registry','licensed_api','partner']).parse(formData.get('source_mode'))
    const sourceProvider=z.string().min(2).max(120).parse(formData.get('source_provider'))
    const evidence=z.string().max(3000).parse(formData.get('evidence_summary')||'')
    const reference=z.string().max(500).parse(formData.get('source_reference')||'')
    const checkedRaw=String(formData.get('checked_at')||'').trim()
    const expiresRaw=String(formData.get('expires_at')||'').trim()
    const checkedAt=checkedRaw?new Date(checkedRaw).toISOString():null
    const expiresAt=expiresRaw?new Date(expiresRaw).toISOString():null
    const {error}=await supabase.rpc('admin_upsert_company_compliance_check',{
      p_check:check,p_company:company,p_check_type:checkType,p_status:status,p_source_mode:sourceMode,
      p_source_provider:sourceProvider,p_evidence_summary:evidence,p_source_reference:reference,
      p_checked_at:checkedAt,p_expires_at:expiresAt
    })
    if(error)throw error
    revalidatePath('/admin/uyum-risk')
    revalidatePath('/islemler')
    revalidatePath('/admin/onay-merkezi')
  })
}

export async function adminSetBillingMode(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const mode=z.enum(['early_access','commercial']).parse(formData.get('mode'))
    const {error}=await supabase.rpc('admin_set_billing_mode',{p_mode:mode})
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminRecordSubscriptionPayment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const company=z.string().uuid().parse(formData.get('company_id'))
    const plan=z.enum(['business_access','unlimited_digital']).parse(formData.get('plan_code'))
    const period=z.enum(['monthly','yearly']).parse(formData.get('period'))
    const seats=z.coerce.number().int().min(1).max(10000).parse(formData.get('seats'))
    const amount=z.coerce.number().positive().max(999999999999).parse(formData.get('amount'))
    const currency=z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD')
    const note=z.string().trim().max(1000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_record_subscription_payment',{
      p_company:company,p_plan:plan,p_period:period,p_seats:seats,p_amount:amount,p_currency:currency,p_note:note
    })
    if(error)throw error
    revalidatePath('/admin/raporlar')
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminRecordCreditPurchase(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const company=z.string().uuid().parse(formData.get('company_id'))
    const credits=z.coerce.number().int().min(1).max(10000000).parse(formData.get('credits'))
    const amount=z.coerce.number().positive().max(999999999999).parse(formData.get('amount'))
    const currency=z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD')
    const note=z.string().trim().max(1000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_record_credit_purchase',{
      p_company:company,p_credits:credits,p_amount:amount,p_currency:currency,p_note:note
    })
    if(error)throw error
    revalidatePath('/admin/raporlar')
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminRecordOtherRevenue(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null
    const type=z.enum(['advertising','service','partnership','other','refund']).parse(formData.get('revenue_type'))
    const amount=z.coerce.number().refine(v=>v!==0&&Math.abs(v)<1e12).parse(formData.get('amount'))
    const currency=z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD')
    const note=z.string().trim().min(3).max(1000).parse(formData.get('note'))
    const {error}=await supabase.rpc('admin_record_other_revenue',{
      p_company:company,p_type:type,p_amount:amount,p_currency:currency,p_note:note
    })
    if(error)throw error
    revalidatePath('/admin/raporlar')
  })
}

export async function openAdminMessageThread(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const subject=z.string().trim().min(3).max(180).parse(formData.get('subject'))
    const body=z.string().trim().min(1).max(8000).parse(formData.get('body'))
    await enforceUserTextModeration(supabase,'admin.message.open',[subject,body])
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null
    const {data,error}=await supabase.rpc('open_admin_message_thread',{
      p_subject:subject,p_body:body,p_company:company
    })
    if(error)throw error
    redirect('/admin-mesajlari/'+data)
  })
}

export async function replyAdminMessageThread(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const thread=z.string().uuid().parse(formData.get('thread_id'))
    const body=z.string().trim().min(1).max(8000).parse(formData.get('body'))
    await enforceUserTextModeration(supabase,'admin.message.reply',[body])
    const {error}=await supabase.rpc('reply_admin_message_thread',{p_thread:thread,p_body:body})
    if(error)throw error
    revalidatePath('/admin-mesajlari/'+thread)
  })
}

export async function adminReplyMessageThread(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('messages.reply')
    const thread=z.string().uuid().parse(formData.get('thread_id'))
    const body=z.string().trim().min(1).max(8000).parse(formData.get('body'))
    const {error}=await supabase.rpc('admin_reply_message_thread',{p_thread:thread,p_body:body})
    if(error)throw error
    revalidatePath('/admin/mesajlar/'+thread)
    revalidatePath('/admin/mesajlar')
  })
}

export async function adminSetMessageThreadStatus(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('messages.reply')
    const thread=z.string().uuid().parse(formData.get('thread_id'))
    const status=z.enum(['open','closed']).parse(formData.get('status'))
    const {error}=await supabase.rpc('admin_set_message_thread_status',{p_thread:thread,p_status:status})
    if(error)throw error
    revalidatePath('/admin/mesajlar/'+thread)
    revalidatePath('/admin/mesajlar')
  })
}

export async function markAdminMessageThreadRead(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    const thread=z.string().uuid().parse(formData.get('thread_id'))
    const {error}=await supabase.rpc('mark_admin_message_thread_read',{p_thread:thread})
    if(error)throw error
    revalidatePath(profile.role==='admin'?'/admin/mesajlar/'+thread:'/admin-mesajlari/'+thread)
  })
}

export async function adminSetPilotInviteActive(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('users.manage')
    const invite=z.string().uuid().parse(formData.get('invite_id'))
    const active=z.enum(['true','false']).parse(formData.get('active'))==='true'
    const {error}=await supabase.rpc('admin_set_pilot_invite_active',{p_invite:invite,p_active:active})
    if(error)throw error
    revalidatePath('/admin/sistem-ayarlari')
    revalidatePath('/admin/users')
  })
}

export async function adminUpdateRuntimeSettings(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const registrationMode=z.enum(['open','invite_only','closed']).parse(formData.get('registration_mode'))
    const signupNotice=z.string().trim().max(1000).parse(formData.get('signup_notice')||'')
    const {error}=await supabase.rpc('admin_update_runtime_settings',{
      p_registration_mode:registrationMode,
      p_signup_notice:signupNotice
    })
    if(error)throw error
    revalidatePath('/admin/sistem-ayarlari')
    revalidatePath('/admin')
    revalidatePath('/auth/signup')
  })
}

export async function adminUpdateTaxSettings(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const rate=z.coerce.number().min(0).max(100).parse(formData.get('turkiye_vat_rate'))
    const {error}=await supabase.rpc('admin_update_tax_settings',{p_turkiye_vat_rate:rate})
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/ucretlendirme')
    revalidatePath('/cuzdan')
  })
}

export async function adminUpdatePricingParameters(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const schema=z.object({
      credit_usd:z.coerce.number().positive().max(100000),
      business_monthly:z.coerce.number().nonnegative().max(10000000),
      business_yearly:z.coerce.number().nonnegative().max(100000000),
      business_users:z.coerce.number().int().min(1).max(10000),
      unlimited_monthly:z.coerce.number().nonnegative().max(10000000),
      unlimited_yearly:z.coerce.number().nonnegative().max(100000000),
      unlimited_users:z.coerce.number().int().min(1).max(10000),
      credit_min:z.coerce.number().int().min(0).max(10000),
      credit_max:z.coerce.number().int().min(0).max(10000),
      high_value_threshold:z.coerce.number().positive().max(1000000000000),
      high_value_cap:z.coerce.number().int().min(0).max(10000)
    }).refine(v=>v.credit_max>=v.credit_min,{message:'Credit üst sınırı alt sınırdan küçük olamaz.'})
    const v=schema.parse({
      credit_usd:formData.get('credit_usd'),
      business_monthly:formData.get('business_monthly'),
      business_yearly:formData.get('business_yearly'),
      business_users:formData.get('business_users'),
      unlimited_monthly:formData.get('unlimited_monthly'),
      unlimited_yearly:formData.get('unlimited_yearly'),
      unlimited_users:formData.get('unlimited_users'),
      credit_min:formData.get('credit_min'),
      credit_max:formData.get('credit_max'),
      high_value_threshold:formData.get('high_value_threshold'),
      high_value_cap:formData.get('high_value_cap')
    })
    const {error}=await supabase.rpc('admin_update_pricing_parameters',{
      p_credit_usd:v.credit_usd,
      p_business_monthly:v.business_monthly,
      p_business_yearly:v.business_yearly,
      p_business_users:v.business_users,
      p_unlimited_monthly:v.unlimited_monthly,
      p_unlimited_yearly:v.unlimited_yearly,
      p_unlimited_users:v.unlimited_users,
      p_credit_min:v.credit_min,
      p_credit_max:v.credit_max,
      p_high_value_threshold:v.high_value_threshold,
      p_high_value_cap:v.high_value_cap
    })
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/ucretlendirme')
    revalidatePath('/firma')
    revalidatePath('/admin')
  })
}

export async function adminUpdateCreditAction(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const action=z.string().trim().min(3).max(100).parse(formData.get('action_code'))
    const credits=z.coerce.number().int().min(0).max(10000).parse(formData.get('base_credits'))
    const included=formData.get('included_unlimited')==='on'
    const active=formData.get('is_active')==='on'
    const {error}=await supabase.rpc('admin_update_credit_action',{
      p_action:action,p_credits:credits,p_included_unlimited:included,p_active:active
    })
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminSetCompanyBillingPlan(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const company=z.string().uuid().parse(formData.get('company_id'))
    const plan=z.enum(['early_access','business_access','unlimited_digital']).parse(formData.get('plan_code'))
    const status=z.enum(['active','paused','cancelled']).parse(formData.get('status'))
    const seats=z.coerce.number().int().min(1).max(10000).parse(formData.get('seats'))
    const {error}=await supabase.rpc('admin_set_company_billing_plan',{
      p_company:company,p_plan:plan,p_status:status,p_seats:seats
    })
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminAdjustCompanyCredits(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const company=z.string().uuid().parse(formData.get('company_id'))
    const delta=z.coerce.number().int().min(-10000000).max(10000000).refine(v=>v!==0).parse(formData.get('delta'))
    const reason=z.string().trim().min(3).max(500).parse(formData.get('reason'))
    const {error}=await supabase.rpc('admin_adjust_company_credits',{
      p_company:company,p_delta:delta,p_reason:reason
    })
    if(error)throw error
    revalidatePath('/admin/ucretlendirme')
    revalidatePath('/firma')
  })
}

export async function adminUpsertUserIdentityCheck(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('compliance.manage')
    const user=z.string().uuid().parse(formData.get('user_id'))
    const status=z.enum(['clear','review','blocked','expired']).parse(formData.get('status'))
    const sourceMode=z.enum(['manual','internal','licensed_api','partner']).parse(formData.get('source_mode'))
    const sourceProvider=z.string().min(2).max(120).parse(formData.get('source_provider'))
    const evidence=z.string().max(2000).parse(formData.get('evidence_summary')||'')
    const reference=z.string().max(500).parse(formData.get('source_reference')||'')
    const checkedRaw=String(formData.get('checked_at')||'').trim()
    const expiresRaw=String(formData.get('expires_at')||'').trim()
    const checkedAt=checkedRaw?new Date(checkedRaw).toISOString():null
    const expiresAt=expiresRaw?new Date(expiresRaw).toISOString():null
    const {error}=await supabase.rpc('admin_upsert_user_identity_check',{
      p_user:user,p_status:status,p_source_mode:sourceMode,p_source_provider:sourceProvider,
      p_evidence_summary:evidence,p_source_reference:reference,p_checked_at:checkedAt,p_expires_at:expiresAt
    })
    if(error)throw error
    revalidatePath('/admin/uyum-risk')
    revalidatePath('/firsatlar')
    revalidatePath('/admin/onay-merkezi')
  })
}

export async function adminUpsertCompanyMemberAuthority(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('compliance.manage')
    const company=z.string().uuid().parse(formData.get('company_id'))
    const user=z.string().uuid().parse(formData.get('user_id'))
    const authorityType=z.enum(['property_represent','property_sign']).parse(formData.get('authority_type'))
    const status=z.enum(['clear','review','blocked','expired']).parse(formData.get('status'))
    const sourceMode=z.enum(['manual','internal','public_registry','licensed_api','partner']).parse(formData.get('source_mode'))
    const sourceProvider=z.string().min(2).max(120).parse(formData.get('source_provider'))
    const evidence=z.string().max(2500).parse(formData.get('evidence_summary')||'')
    const reference=z.string().max(500).parse(formData.get('source_reference')||'')
    const checkedRaw=String(formData.get('checked_at')||'').trim()
    const expiresRaw=String(formData.get('expires_at')||'').trim()
    const checkedAt=checkedRaw?new Date(checkedRaw).toISOString():null
    const expiresAt=expiresRaw?new Date(expiresRaw).toISOString():null
    const {error}=await supabase.rpc('admin_upsert_company_member_authority',{
      p_company:company,p_user:user,p_authority_type:authorityType,p_status:status,p_source_mode:sourceMode,
      p_source_provider:sourceProvider,p_evidence_summary:evidence,p_source_reference:reference,
      p_checked_at:checkedAt,p_expires_at:expiresAt
    })
    if(error)throw error
    revalidatePath('/admin/uyum-risk')
    revalidatePath('/firsatlar')
  })
}

export async function adminSetProviderStatus(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase } = await requirePlatformAdmin('approvals.manage')
  const provider_id=z.string().uuid().parse(formData.get('provider_id'))
  const status=z.enum(['pending','verified','suspended','rejected']).parse(formData.get('status'))
  const {error}=await supabase.rpc('admin_set_provider_status',{p_provider:provider_id,p_status:status})
  if(error) throw error
  revalidatePath('/admin/providers')
  revalidatePath('/admin/providers/'+String(formData.get('provider_id')||''))
    revalidatePath('/admin/onay-merkezi')
  })
}

export async function adminUpdateCase(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase } = await requirePlatformAdmin('approvals.manage')
  const case_id=z.string().uuid().parse(formData.get('case_id'))
  const status=z.enum(['open','investigating','waiting_party','resolved','closed']).parse(formData.get('status'))
  const resolution=String(formData.get('resolution')||'')
  const {error}=await supabase.rpc('admin_update_case',{p_case:case_id,p_status:status,p_resolution:resolution})
  if(error) throw error
  revalidatePath('/admin/cases')
    revalidatePath('/admin/onay-merkezi')
  })
}

export async function updateProviderProfile(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user } = await requireRole('provider')
  const { data: memberships } = await supabase.from('company_members').select('company_id').eq('user_id',user.id)
  const companyIds=memberships?.map((x:{company_id:string})=>x.company_id)||[]
  const {data:sp}=await supabase.from('service_providers').select('id').in('company_id',companyIds).limit(1).single()
  if(!sp) throw new Error('Servis profili bulunamadı')
  const split=(v:FormDataEntryValue|null)=>String(v||'').split(',').map(x=>x.trim()).filter(Boolean)
  const {error}=await supabase.from('service_providers').update({
    brands:split(formData.get('brands')),
    device_categories:split(formData.get('device_categories')),
    cities:split(formData.get('cities')),
    express_service:formData.get('express_service')==='on',
    onsite_service:formData.get('onsite_service')==='on',
    warranty_months:z.coerce.number().int().min(1).max(36).parse(formData.get('warranty_months')),
  }).eq('id',sp.id)
  if(error) throw error
  revalidatePath('/firma')
  })
}

export async function uploadProviderDocument(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user } = await requireRole('provider')
  const { data: memberships } = await supabase.from('company_members').select('company_id').eq('user_id',user.id)
  const companyIds=memberships?.map((x:{company_id:string})=>x.company_id)||[]
  const {data:sp}=await supabase.from('service_providers').select('id').in('company_id',companyIds).limit(1).single()
  if(!sp) throw new Error('Servis profili bulunamadı')
  const doc_type=z.string().min(2).parse(formData.get('doc_type'))
  const stored=await validatedStoredFile(
    formData,supabase,'provider-docs',sp.id+'/',10*1024*1024,
    ['application/pdf','image/jpeg','image/png']
  )
  const {error}=await supabase.from('provider_documents').insert({provider_id:sp.id,doc_type,storage_path:stored.path})
  if(error)throw error
  revalidatePath('/firma')
  })
}


export async function withdrawQuote(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase } = await requireRole('provider')
  const quote_id=z.string().uuid().parse(formData.get('quote_id'))
  const {error}=await supabase.rpc('withdraw_quote',{p_quote:quote_id})
  if(error) throw error
  revalidatePath('/provider/quotes')
  })
}

export async function declineMatch(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase } = await requireRole('provider')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const {error}=await supabase.rpc('decline_match',{p_request:request_id})
  if(error) throw error
  revalidatePath('/provider/jobs')
  })
}

export async function cancelRequest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase } = await requireRole('customer')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const {error}=await supabase.rpc('cancel_request',{p_request:request_id})
  if(error) throw error
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function submitDiagnosisAndFinalPrice(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requireRoleOrPlatformPermission(['provider'],'operations.manage')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const diagnosis=z.string().min(5).max(8000).parse(formData.get('diagnosis'))
  await enforceUserTextModeration(supabase,'service.diagnosis',[diagnosis])
  const final_price=z.coerce.number().positive().parse(formData.get('final_price'))
  const {error}=await supabase.rpc('submit_diagnosis_and_final_price',{p_request:request_id,p_diagnosis:diagnosis,p_final_price:final_price})
  if(error) throw error
  revalidatePath('/provider/jobs/'+request_id)
  revalidatePath('/customer/requests/'+request_id)
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function approveFinalRepairPrice(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requireRole('customer')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const {error}=await supabase.rpc('approve_final_repair_price',{p_request:request_id,p_expected_price:z.coerce.number().positive().parse(formData.get('expected_price')),p_expected_revision:z.string().parse(formData.get('expected_revision'))})
  if(error) throw error
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function setWorkPerformed(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requireRoleOrPlatformPermission(['provider'],'operations.manage')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const work=z.string().min(5).max(8000).parse(formData.get('work_performed'))
  const {error}=await supabase.rpc('set_work_performed',{p_request:request_id,p_work:work})
  if(error) throw error
  revalidatePath('/provider/jobs/'+request_id)
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function addTestReport(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requireRoleOrPlatformPermission(['provider'],'operations.manage')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const result=z.enum(['pass','fail','conditional']).parse(formData.get('result'))
  const minutes=z.coerce.number().int().min(0).max(100000).parse(formData.get('test_duration_minutes')||0)
  const details=z.string().trim().min(5).max(8000).parse(formData.get('details')||'')
  const {error}=await supabase.rpc('add_test_report',{p_request:request_id,p_result:result,p_minutes:minutes,p_details:details})
  if(error) throw error
  revalidatePath('/provider/jobs/'+request_id)
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function openWarrantyClaim(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requireRole('customer')
  const warranty_id=z.string().uuid().parse(formData.get('warranty_id'))
  const description=z.string().min(10).max(8000).parse(formData.get('description'))
  const {error}=await supabase.rpc('open_warranty_claim',{p_warranty:warranty_id,p_description:description})
  if(error) throw error
  revalidatePath('/customer/warranties')
  })
}

export async function adminSetUserActive(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requirePlatformAdmin('users.manage')
  const user_id=z.string().uuid().parse(formData.get('user_id'))
  const active=z.enum(['true','false']).parse(formData.get('active'))==='true'
  const {error}=await supabase.rpc('admin_set_user_active',{p_user:user_id,p_active:active})
  if(error) throw error
  revalidatePath('/admin/users')
  })
}

export async function adminSetProviderDocumentStatus(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requirePlatformAdmin('approvals.manage')
  const document_id=z.string().uuid().parse(formData.get('document_id'))
  const status=z.enum(['pending','approved','rejected']).parse(formData.get('status'))
  const expires=String(formData.get('expires_on')||'')
  if(expires)z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(expires)
  const {error}=await supabase.rpc('admin_set_provider_document_status',{p_document:document_id,p_status:status,p_expires_on:expires||null})
  if(error) throw error
  revalidatePath('/admin/providers')
  })
}

export async function rateProvider(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user }=await requireRole('customer')
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const provider_id=z.string().uuid().parse(formData.get('provider_id'))
  const score=z.coerce.number().int().min(1).max(5).parse(formData.get('score'))
  const comment=z.string().max(2000).parse(formData.get('comment')||'')
  await enforceUserTextModeration(supabase,'provider.rating',[comment])
  const {error}=await supabase.from('provider_ratings').insert({request_id,provider_id,created_by:user.id,score,comment})
  if(error) throw error
  revalidatePath('/customer/requests/'+request_id)
  })
}

export async function adminRecordManualTransaction(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase }=await requirePlatformOwnerUnlocked()
  const request_id=z.string().uuid().parse(formData.get('request_id'))
  const gross=z.coerce.number().nonnegative().parse(formData.get('gross_amount'))
  const fee=z.coerce.number().nonnegative().parse(formData.get('platform_fee'))
  const status=z.enum(['pending','authorized','paid','refunded','failed']).parse(formData.get('status'))
  const {error}=await supabase.rpc('admin_record_manual_transaction',{p_request:request_id,p_gross:gross,p_fee:fee,p_status:status})
  if(error) throw error
  revalidatePath('/admin/finance')
  })
}

export async function updateAccountSettings(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const { supabase, user }=await requireUser()
  const full_name=z.string().min(2).max(150).parse(formData.get('full_name'))
  const phone=z.string().max(40).parse(formData.get('phone')||'')
  const job_title=z.string().max(120).parse(formData.get('job_title')||'')
  const company_name=z.string().max(200).parse(formData.get('company_name')||'')
  const city=z.string().max(100).parse(formData.get('city')||'')
  const sector=z.string().max(160).parse(formData.get('sector')||'')
  const website=z.string().max(300).parse(formData.get('website')||'')
  const tax_number=z.string().max(30).parse(formData.get('tax_number')||'')
  const address=z.string().max(500).parse(formData.get('address')||'')
  const {error}=await supabase.rpc('update_account_settings_v2',{
    p_full_name:full_name,p_phone:phone,p_job_title:job_title,p_name:company_name,p_city:city,
    p_sector:sector,p_website:website,p_tax:tax_number,p_address:address
  })
  if(error) throw error
  revalidatePath('/settings')
  revalidatePath('/firma')
  })
}


export async function saveUserPersonalization(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
    const {supabase}=await requireUser()
    const parseList=(name:string)=>Array.from(new Set(
      String(formData.get(name)||'')
        .split(/[,;\n]/)
        .map(v=>v.trim())
        .filter(Boolean)
    )).slice(0,30)
    const business=parseList('business_interests')
    const hobbies=parseList('hobbies')
    const favorites=parseList('favorite_topics')
    const businessWeight=z.coerce.number().int().min(0).max(5).parse(formData.get('business_weight')||3)
    const hobbyWeight=z.coerce.number().int().min(0).max(5).parse(formData.get('hobby_weight')||4)
    const favoriteWeight=z.coerce.number().int().min(0).max(5).parse(formData.get('favorite_weight')||4)
    const {error}=await supabase.rpc('upsert_user_personalization_preferences',{
      p_business_interests:business,
      p_hobbies:hobbies,
      p_favorite_topics:favorites,
      p_business_weight:businessWeight,
      p_hobby_weight:hobbyWeight,
      p_favorite_weight:favoriteWeight
    })
    if(error)throw error
    revalidatePath('/settings')
    revalidatePath('/akis')
    revalidatePath('/kesfet')
  })
}

export async function rejectFinalRepairPrice(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const {supabase}=await requireRole('customer')
  const id=z.string().uuid().parse(formData.get('request_id'))
  const reason=z.string().trim().min(5).max(2000).parse(formData.get('reason'))
  const {error}=await supabase.rpc('reject_final_repair_price',{p_request:id,p_reason:reason})
  if(error) throw error
  revalidatePath('/customer/requests/'+id)
  })
}

export async function approveConditionalTest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
  const {supabase}=await requireRole('customer')
  const id=z.string().uuid().parse(formData.get('request_id'))
  const report=z.string().uuid().parse(formData.get('report_id'))
  const {error}=await supabase.rpc('approve_conditional_test',{p_request:id,p_report:report})
  if(error) throw error
  revalidatePath('/customer/requests/'+id)
  })
}

export async function matchRequest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
    const {supabase}=await requireRoleOrPlatformPermission(['customer'],'operations.manage')
    const id=z.string().uuid().parse(formData.get('request_id'))
    const {error}=await supabase.rpc('match_request_to_providers',{p_request_id:id})
    if(error) throw error
    revalidatePath('/admin/requests/'+id)
    revalidatePath('/customer/requests/'+id)
  })
}


export async function createDevice(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer')
    const brand=z.string().min(1).max(100).parse(formData.get('brand'))
    const model=z.string().min(1).max(150).parse(formData.get('model'))
    const serial=z.string().max(150).parse(formData.get('serial')||'')
    const category=z.enum(['Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other']).parse(formData.get('category'))
    const site=z.string().max(200).parse(formData.get('site_location')||'')
    const notes=z.string().max(2000).parse(formData.get('notes')||'')
    const {error}=await supabase.rpc('create_device_for_current_user',{p_brand:brand,p_model:model,p_serial:serial,p_category:category,p_site_location:site,p_notes:notes})
    if(error) throw error
    revalidatePath('/customer/devices')
  })
}

export async function updateDevice(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer')
    const id=z.string().uuid().parse(formData.get('device_id'))
    const brand=z.string().min(1).max(100).parse(formData.get('brand'))
    const model=z.string().min(1).max(150).parse(formData.get('model'))
    const serial=z.string().max(150).parse(formData.get('serial')||'')
    const category=z.enum(['Servo Drive','Inverter / VFD','PLC','HMI','Power Supply','Other']).parse(formData.get('category'))
    const site=z.string().max(200).parse(formData.get('site_location')||'')
    const notes=z.string().max(2000).parse(formData.get('notes')||'')
    const {error}=await supabase.rpc('update_device_for_current_user',{p_device:id,p_brand:brand,p_model:model,p_serial:serial,p_category:category,p_site_location:site,p_notes:notes})
    if(error) throw error
    revalidatePath('/customer/devices')
  })
}

export async function adminCreatePilotInvite(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('users.manage')
    const code=z.string().min(10).max(120).parse(formData.get('code'))
    const email=z.string().email().optional().or(z.literal('')).parse(String(formData.get('email')||''))
    const maxUses=z.coerce.number().int().min(1).max(1000).parse(formData.get('max_uses')||1)
    const expiresRaw=String(formData.get('expires_at')||'')
    const expires=expiresRaw?new Date(expiresRaw).toISOString():null
    const {error}=await supabase.rpc('admin_create_pilot_invite',{p_code:code,p_email:email||null,p_max_uses:maxUses,p_expires_at:expires})
    if(error) throw error
    revalidatePath('/admin/users')
  })
}


export async function createRentalRequest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer')
    const category=z.string().min(2).max(120).parse(formData.get('item_category'))
    const item=z.string().min(2).max(200).parse(formData.get('item_name'))
    const specs=z.string().max(5000).parse(formData.get('specifications')||'')
    await enforceUserTextModeration(supabase,'rental.request',[item,specs])
    const quantity=z.coerce.number().int().min(1).max(10000).parse(formData.get('quantity')||1)
    const starts=z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(formData.get('starts_on'))
    const ends=z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(formData.get('ends_on'))
    const city=z.string().min(2).max(100).parse(formData.get('city'))
    const address=z.string().max(700).parse(formData.get('delivery_address')||'')
    const urgency=z.enum(['normal','urgent','production_stopped']).parse(formData.get('urgency'))
    const {data:id,error}=await supabase.rpc('create_rental_request',{
      p_category:category,p_item_name:item,p_specifications:specs,p_quantity:quantity,
      p_starts_on:starts,p_ends_on:ends,p_city:city,p_delivery_address:address,p_urgency:urgency
    })
    if(error) throw error
    redirect('/kirala/talepler/'+id)
  })
}

export async function submitRentalOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('provider')
    const request=z.string().uuid().parse(formData.get('request_id'))
    const daily=z.coerce.number().positive().parse(formData.get('daily_rate'))
    const deposit=z.coerce.number().nonnegative().parse(formData.get('deposit')||0)
    const delivery=z.coerce.number().nonnegative().parse(formData.get('delivery_fee')||0)
    const hours=z.coerce.number().int().min(1).max(8760).parse(formData.get('delivery_hours'))
    const notes=z.string().max(4000).parse(formData.get('notes')||'')
    await enforceUserTextModeration(supabase,'rental.offer',[notes])
    const {error}=await supabase.rpc('submit_rental_offer',{
      p_request:request,p_daily_rate:daily,p_deposit:deposit,p_delivery_fee:delivery,
      p_delivery_hours:hours,p_notes:notes
    })
    if(error) throw error
    revalidatePath('/provider/rentals')
    revalidatePath('/provider/rentals/'+request)
    revalidatePath('/kirala/talepler/'+request)
  })
}

export async function withdrawRentalOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('provider')
    const offer=z.string().uuid().parse(formData.get('offer_id'))
    const request=z.string().uuid().parse(formData.get('request_id'))
    const {error}=await supabase.rpc('withdraw_rental_offer',{p_offer:offer})
    if(error) throw error
    revalidatePath('/provider/rentals/'+request)
    revalidatePath('/kirala/talepler/'+request)
  })
}

export async function acceptRentalOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer')
    const offer=z.string().uuid().parse(formData.get('offer_id'))
    const request=z.string().uuid().parse(formData.get('request_id'))
    const {error}=await supabase.rpc('accept_rental_offer',{p_offer:offer})
    if(error) throw error
    revalidatePath('/kirala/talepler')
    revalidatePath('/kirala/talepler/'+request)
    revalidatePath('/provider/rentals/'+request)
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+request)
    redirect('/islemler/'+request)
  })
}

export async function cancelRentalRequest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer')
    const request=z.string().uuid().parse(formData.get('request_id'))
    const {error}=await supabase.rpc('cancel_rental_request',{p_request:request})
    if(error) throw error
    revalidatePath('/kirala/talepler')
    revalidatePath('/kirala/talepler/'+request)
  })
}

export async function setRentalStatus(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('provider','admin')
    const request=z.string().uuid().parse(formData.get('request_id'))
    const status=z.enum(['delivered','returned']).parse(formData.get('status'))
    const {error}=await supabase.rpc('set_rental_status',{p_request:request,p_status:status})
    if(error) throw error
    revalidatePath('/provider/rentals')
    revalidatePath('/provider/rentals/'+request)
    revalidatePath('/kirala/talepler/'+request)
  })
}

export async function completeRentalRequest(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer','admin')
    const request=z.string().uuid().parse(formData.get('request_id'))
    const {error}=await supabase.rpc('complete_rental_request',{p_request:request})
    if(error) throw error
    revalidatePath('/kirala/talepler')
    revalidatePath('/kirala/talepler/'+request)
    revalidatePath('/provider/rentals')
    revalidatePath('/provider/rentals/'+request)
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+request)
    revalidatePath('/firma')
  })
}

export async function adminSetProviderRentalEnabled(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('approvals.manage')
    const provider=z.string().uuid().parse(formData.get('provider_id'))
    const enabled=z.enum(['true','false']).parse(formData.get('enabled'))==='true'
    const {error}=await supabase.rpc('admin_set_provider_rental_enabled',{p_provider:provider,p_enabled:enabled})
    if(error) throw error
    revalidatePath('/admin/providers')
    revalidatePath('/admin/providers/'+provider)
    revalidatePath('/firma')
  })
}


export async function createTransferListing(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(!['customer','provider'].includes(profile.role)) throw new Error('Bu işlem için firma hesabı gerekir.')
    const num=(name:string)=>{const raw=String(formData.get(name)||'').trim();return raw?Number(raw):null}
    const category=z.enum(['machine','industrial_electronics','test_measurement','surplus_spare','lot_line']).parse(formData.get('category'))
    const title=z.string().min(3).max(220).parse(formData.get('title'))
    const description=z.string().min(10).max(12000).parse(formData.get('description'))
    await enforceUserTextModeration(supabase,'transfer.listing',[title,description,String(formData.get('condition_notes')||''),String(formData.get('contact_note')||'')])
    const condition=z.enum(['unused','working','tested','untested','faulty','incomplete','for_parts']).parse(formData.get('condition'))
    const saleMode=z.enum(['fixed_price','offers','negotiation']).parse(formData.get('sale_mode'))
    const currency=z.enum(['TRY','USD','EUR']).parse(formData.get('currency'))
    const price=num('asking_price')
    if(saleMode==='fixed_price' && (!price || price<=0)) throw new Error('Sabit fiyatlı kayıt için satış bedeli zorunludur.')
    const year=num('manufacture_year')
    const hours=num('operating_hours')
    const qty=num('quantity')??1
    const available=String(formData.get('available_from')||'').trim()||null
    const {data:id,error}=await supabase.rpc('create_transfer_listing',{
      p_category:category,p_title:title,p_description:description,
      p_brand:String(formData.get('brand')||''),p_model:String(formData.get('model')||''),p_serial:String(formData.get('serial_number')||''),
      p_year:year,p_operating_hours:hours,p_quantity:qty,p_unit:String(formData.get('unit')||'adet'),
      p_condition:condition,p_condition_notes:String(formData.get('condition_notes')||''),
      p_sale_mode:saleMode,p_asking_price:price,p_currency:currency,p_city:String(formData.get('city')||''),
      p_location_summary:String(formData.get('location_summary')||''),p_exact_address:String(formData.get('exact_address')||''),
      p_contact_note:String(formData.get('contact_note')||''),p_capacity:String(formData.get('capacity')||''),
      p_power:String(formData.get('power')||''),p_dimensions_weight:String(formData.get('dimensions_weight')||''),
      p_dismantling_required:formData.get('dismantling_required')==='on',
      p_loading_responsibility:String(formData.get('loading_responsibility')||''),
      p_inspection_available:formData.get('inspection_available')==='on',p_available_from:available
    })
    if(error) throw error

    redirect('/devir/'+id)
  })
}

export async function uploadTransferMedia(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireUser()
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const stored=await validatedStoredFile(
      formData,supabase,'transfer-media',listing+'/',15*1024*1024,
      ['image/jpeg','image/png','image/webp','application/pdf','video/mp4']
    )
    const {error}=await supabase.from('transfer_media').insert({
      listing_id:listing,uploaded_by:user.id,storage_path:stored.path,media_type:stored.mediaType
    })
    if(error)throw error
    revalidatePath('/devir/'+listing)
  })
}

export async function submitTransferOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const kind=z.enum(['offer','interest']).parse(formData.get('kind'))
    const currency=z.enum(['TRY','USD','EUR']).parse(formData.get('currency'))
    const raw=String(formData.get('amount')||'').trim()
    const amount=kind==='offer'?z.coerce.number().positive().parse(raw):null
    const note=z.string().max(4000).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'transfer.offer',[note])
    const {error}=await supabase.rpc('submit_transfer_offer',{
      p_listing:listing,p_kind:kind,p_amount:amount,p_currency:currency,p_note:note,
      p_inspection:formData.get('inspection_requested')==='on'
    })
    if(error) throw error
    revalidatePath('/devir/'+listing)
  })
}

export async function withdrawTransferOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const offer=z.string().uuid().parse(formData.get('offer_id'))
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const {error}=await supabase.rpc('withdraw_transfer_offer',{p_offer:offer})
    if(error) throw error
    revalidatePath('/devir/'+listing)
  })
}

export async function acceptTransferOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const offer=z.string().uuid().parse(formData.get('offer_id'))
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const {error}=await supabase.rpc('accept_transfer_offer',{p_offer:offer})
    if(error) throw error
    revalidatePath('/devir')
    revalidatePath('/devir/'+listing)
    revalidatePath('/admin/devir')
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+listing)
    redirect('/islemler/'+listing)
  })
}

export async function withdrawTransferListing(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const {error}=await supabase.rpc('withdraw_transfer_listing',{p_listing:listing})
    if(error) throw error
    revalidatePath('/devir')
    revalidatePath('/devir/'+listing)
  })
}

export async function completeTransferListing(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const {error}=await supabase.rpc('complete_transfer_listing',{p_listing:listing})
    if(error) throw error
    revalidatePath('/devir')
    revalidatePath('/devir/'+listing)
    revalidatePath('/admin/devir')
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+listing)
    revalidatePath('/firma')
  })
}

export async function adminReviewTransferListing(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('trade.manage')
    const listing=z.string().uuid().parse(formData.get('listing_id'))
    const status=z.enum(['published','rejected']).parse(formData.get('status'))
    const note=z.string().max(3000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_review_transfer_listing',{p_listing:listing,p_status:status,p_note:note})
    if(error) throw error
    revalidatePath('/admin/devir')
    revalidatePath('/devir')
    revalidatePath('/devir/'+listing)
  })
}


export async function createMarketPost(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile,user}=await requireUser()
    if(!['customer','provider'].includes(profile.role)) throw new Error('Bu işlem için firma hesabı gerekir.')
    const kind=z.enum(['goods_demand','goods_supply','service_demand','service_supply']).parse(formData.get('kind'))
    const category=z.string().min(2).max(120).parse(formData.get('category'))
    const title=z.string().min(3).max(220).parse(formData.get('title'))
    const description=z.string().min(10).max(8000).parse(formData.get('description'))
    const technicalRequirements=z.string().max(5000).parse(formData.get('technical_requirements')||'')
    const rawQty=String(formData.get('quantity')||'').trim()
    const quantity=rawQty?z.coerce.number().positive().parse(rawQty):null
    const unit=z.string().max(40).parse(formData.get('unit')||'')
    const city=z.string().min(2).max(100).parse(formData.get('city'))
    const country=z.string().min(2).max(100).parse(formData.get('country')||'TÜRKİYE')
    const delivery=String(formData.get('delivery_date')||'').trim()||null
    const deadline=String(formData.get('offer_deadline')||'').trim()||null
    const presentationType=z.enum(['product','service','distributorship','investment','technology','property','logistics','procurement','other']).parse(formData.get('presentation_type')||'other')
    const commercialModel=z.enum(['quote','fixed_price','starting_from','negotiable','contact']).parse(formData.get('commercial_model')||'quote')
    const priceRaw=String(formData.get('price')||'').trim()
    const price=priceRaw?z.coerce.number().positive().parse(priceRaw):null
    const currency=z.enum(['TRY','USD','EUR','GBP']).parse(formData.get('currency')||'USD')
    const budgetMinRaw=String(formData.get('budget_min')||'').trim()
    const budgetMaxRaw=String(formData.get('budget_max')||'').trim()
    const budgetMin=budgetMinRaw?z.coerce.number().positive().parse(budgetMinRaw):null
    const budgetMax=budgetMaxRaw?z.coerce.number().positive().parse(budgetMaxRaw):null
    if(budgetMin!=null&&budgetMax!=null&&budgetMax<budgetMin)throw new Error('Azami bütçe asgari bütçeden düşük olamaz.')
    const minimumRaw=String(formData.get('minimum_order')||'').trim()
    const minimumOrder=minimumRaw?z.coerce.number().positive().parse(minimumRaw):null
    const minimumOrderUnit=z.string().max(40).parse(formData.get('minimum_order_unit')||'')
    const leadRaw=String(formData.get('lead_time_days')||'').trim()
    const leadTimeDays=leadRaw?z.coerce.number().int().min(0).max(3650).parse(leadRaw):null
    const targetMarkets=String(formData.get('target_markets')||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,20)
    const hsCode=z.string().max(20).parse(formData.get('hs_code')||'')
    const originCountry=z.string().max(100).parse(formData.get('origin_country')||'')
    const exportMarkets=String(formData.get('export_markets')||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,30)
    const verificationNote=z.string().max(1200).parse(formData.get('verification_note')||'')
    await enforceUserTextModeration(supabase,'market.post',[title,description,technicalRequirements,verificationNote])
    const manualSmartTags=String(formData.get('smart_tags')||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,8)
    if(manualSmartTags.some(x=>x.length<2||x.length>60))throw new Error('SmartTag etiketleri 2–60 karakter arasında olmalıdır.')
    if(['fixed_price','starting_from'].includes(commercialModel)&&price==null)throw new Error('Seçilen fiyat modelinde fiyat zorunludur.')
    const {paths,types}=await validatedStoredMedia(formData,user.id,supabase,'opportunity-media')
    const {data:id,error}=await supabase.rpc('create_market_post_v6',{
      p_kind:kind,p_category:category,p_title:title,p_description:description,p_technical_requirements:technicalRequirements,
      p_quantity:quantity,p_unit:unit,p_city:city,p_country:country,p_delivery_date:delivery,p_offer_deadline:deadline,
      p_presentation_type:presentationType,p_commercial_model:commercialModel,p_price:price,p_currency:currency,
      p_budget_min:budgetMin,p_budget_max:budgetMax,
      p_minimum_order:minimumOrder,p_minimum_order_unit:minimumOrderUnit,p_lead_time_days:leadTimeDays,
      p_target_markets:targetMarkets,p_verification_note:verificationNote,
      p_hs_code:hsCode,p_origin_country:originCountry,p_export_markets:exportMarkets,
      p_media_paths:paths,p_media_types:types
    })
    if(error)throw error
    if(manualSmartTags.length){
      const {error:tagError}=await supabase.rpc('set_market_post_manual_smart_tags',{p_post:id,p_tags:manualSmartTags})
      if(tagError)throw tagError
    }
    redirect('/firsatlar/'+id)
  })
}

export async function submitMarketResponse(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const responseKind=z.enum(['offer','interest']).parse(formData.get('response_kind'))
    const raw=String(formData.get('amount')||'').trim()
    const amount=responseKind==='offer'?z.coerce.number().positive().parse(raw):null
    const currency=z.enum(['TRY','USD','EUR']).parse(formData.get('currency'))
    const leadRaw=String(formData.get('lead_time_days')||'').trim()
    const lead=leadRaw?z.coerce.number().int().min(0).max(3650).parse(leadRaw):null
    const note=z.string().max(4000).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'market.response',[note])
    const {data:result,error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'market.submit_response',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{
        post_id:post,response_kind:responseKind,amount,currency,
        lead_time_days:lead,note
      }
    })
    if(error) throw error
    const responseId=(result as any)?.response_id||null
    await supabase.rpc('enqueue_system_job',{
      p_job_type:'ad.attribution.direct',
      p_payload:{event_type:'offer',subject_type:'market_post',subject_id:post,reference_id:String(responseId||post)},
      p_idempotency_key:'ad-offer:'+String(responseId||post),
      p_company:null,
      p_max_attempts:5
    })
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/kesfet')
    revalidatePath('/')
  })
}

export async function withdrawMarketResponse(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const response=z.string().uuid().parse(formData.get('response_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('withdraw_market_response',{p_response:response})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
  })
}

export async function acceptMarketResponse(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const response=z.string().uuid().parse(formData.get('response_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'market.accept_response',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{response_id:response}
    })
    if(error) throw error
    await supabase.rpc('enqueue_system_job',{
      p_job_type:'ad.attribution.market_accept',
      p_payload:{response_id:response},
      p_idempotency_key:'ad-market-accept:'+response,
      p_company:null,
      p_max_attempts:5
    })
    revalidatePath('/firsatlar')
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/firsatlar/'+post+'/karsilastir')
    revalidatePath('/teklifler')
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+post)
    revalidatePath('/kesfet')
    revalidatePath('/')
    redirect('/islemler/'+post)
  })
}

export async function completeMarketPost(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'market.complete',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{post_id:post}
    })
    if(error) throw error
    await supabase.rpc('enqueue_system_job',{
      p_job_type:'ad.attribution.market_transaction',
      p_payload:{post_id:post},
      p_idempotency_key:'ad-market-transaction:'+post,
      p_company:null,
      p_max_attempts:5
    })
    revalidatePath('/firsatlar')
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/islemler')
    revalidatePath('/islemler/'+post)
    revalidatePath('/firma')
    revalidatePath('/kesfet')
    revalidatePath('/')
  })
}

export async function withdrawMarketPost(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('withdraw_market_post',{p_post:post})
    if(error) throw error
    revalidatePath('/firsatlar')
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/kesfet')
    revalidatePath('/')
  })
}

export async function adminSetMarketPostStatus(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('trade.manage')
    const post=z.string().uuid().parse(formData.get('post_id'))
    const status=z.enum(['active','suspended']).parse(formData.get('status'))
    const {error}=await supabase.rpc('admin_set_market_post_status',{p_post:post,p_status:status})
    if(error) throw error
    revalidatePath('/admin/firsatlar')
    revalidatePath('/kesfet')
    revalidatePath('/')
  })
}


export async function createSavedSearch(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const name=z.string().min(2).max(120).parse(formData.get('name'))
    const query=z.string().max(300).parse(formData.get('query')||'')
    const filter=z.enum(['all','demand','supply','goods','services','servis','kirala','devir']).parse(formData.get('filter_type')||'all')
    const category=z.string().max(120).parse(formData.get('category')||'')
    const city=z.string().max(100).parse(formData.get('city')||'')
    const hsCode=z.string().max(20).parse(formData.get('hs_code')||'')
    const frequency=z.enum(['instant','daily','weekly']).parse(formData.get('alert_frequency')||'instant')
    const minScore=z.coerce.number().int().min(40).max(95).parse(formData.get('min_match_score')||60)
    const {error}=await supabase.rpc('create_saved_search_v3',{
      p_name:name,p_query:query,p_filter_type:filter,p_category:category,p_city:city,p_hs_code:hsCode,
      p_alert_frequency:frequency,p_min_match_score:minScore
    })
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
    revalidatePath('/kesfet')
  })
}

export async function setSavedSearchActive(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const id=z.string().uuid().parse(formData.get('search_id'))
    const active=String(formData.get('active'))==='true'
    const {error}=await supabase.rpc('set_saved_search_active',{p_search:id,p_active:active})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
  })
}

export async function updateSavedSearchAlertSettings(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const id=z.string().uuid().parse(formData.get('search_id'))
    const frequency=z.enum(['instant','daily','weekly']).parse(formData.get('alert_frequency'))
    const minScore=z.coerce.number().int().min(40).max(95).parse(formData.get('min_match_score'))
    const {error}=await supabase.rpc('update_saved_search_alert_settings',{
      p_search:id,p_alert_frequency:frequency,p_min_match_score:minScore
    })
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
    revalidatePath('/notifications')
  })
}

export async function deleteSavedSearch(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const id=z.string().uuid().parse(formData.get('search_id'))
    const {error}=await supabase.rpc('delete_saved_search',{p_search:id})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
  })
}

export async function createSourcingProject(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const name=z.string().min(2).max(180).parse(formData.get('name'))
    const sourceRaw=String(formData.get('source_post_id')||'').trim()
    const source=sourceRaw?z.string().uuid().parse(sourceRaw):null
    const target=z.enum(['goods_supply','service_supply']).parse(formData.get('target_kind'))
    const query=z.string().max(300).parse(formData.get('query')||'')
    const category=z.string().max(120).parse(formData.get('category')||'')
    const city=z.string().max(100).parse(formData.get('city')||'')
    const notes=z.string().max(4000).parse(formData.get('notes')||'')
    const {data:id,error}=await supabase.rpc('create_sourcing_project',{
      p_name:name,p_source_post:source,p_target_kind:target,p_query:query,p_category:category,p_city:city,p_notes:notes
    })
    if(error) throw error
    redirect('/firsatlar/tedarik/'+id)
  })
}

export async function addSourcingShortlist(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const candidate=z.string().uuid().parse(formData.get('candidate_post_id'))
    const note=z.string().max(2000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('add_sourcing_shortlist',{p_project:project,p_candidate:candidate,p_note:note})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}

export async function removeSourcingShortlist(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const shortlist=z.string().uuid().parse(formData.get('shortlist_id'))
    const {error}=await supabase.rpc('remove_sourcing_shortlist',{p_shortlist:shortlist})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}

export async function setSourcingShortlistStage(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const shortlist=z.string().uuid().parse(formData.get('shortlist_id'))
    const stage=z.enum(['saved','contacted','responded','selected','rejected']).parse(formData.get('stage'))
    const {error}=await supabase.rpc('set_sourcing_shortlist_stage',{p_shortlist:shortlist,p_stage:stage})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}

export async function updateSourcingProject(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const name=z.string().min(2).max(180).parse(formData.get('name'))
    const query=z.string().max(300).parse(formData.get('query')||'')
    const category=z.string().max(120).parse(formData.get('category')||'')
    const city=z.string().max(100).parse(formData.get('city')||'')
    const notes=z.string().max(4000).parse(formData.get('notes')||'')
    const {error}=await supabase.rpc('update_sourcing_project',{
      p_project:project,p_name:name,p_query:query,p_category:category,p_city:city,p_notes:notes
    })
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}

export async function setSourcingProjectMemberAccess(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const user=z.string().uuid().parse(formData.get('user_id'))
    const on=(name:string)=>formData.get(name)==='on'
    const {error}=await supabase.rpc('set_sourcing_project_member_access',{
      p_project:project,p_user:user,p_can_view:on('can_view'),p_can_edit:on('can_edit'),
      p_can_shortlist:on('can_shortlist'),p_can_decide:on('can_decide'),p_can_manage_access:on('can_manage_access')
    })
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}

export async function setSourcingProjectStatus(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const project=z.string().uuid().parse(formData.get('project_id'))
    const status=z.enum(['active','paused','completed']).parse(formData.get('status'))
    const {error}=await supabase.rpc('set_sourcing_project_status',{p_project:project,p_status:status})
    if(error) throw error
    revalidatePath('/firsatlar/tedarik')
    revalidatePath('/firsatlar/tedarik/'+project)
  })
}


export async function createConnectSession(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const marketResponseRaw=String(formData.get('market_response_id')||'').trim()
    const operationRaw=String(formData.get('operation_id')||'').trim()
    const marketResponse=marketResponseRaw?z.string().uuid().parse(marketResponseRaw):null
    const operation=operationRaw?z.string().uuid().parse(operationRaw):null
    const requestedStart=z.string().min(10).parse(formData.get('requested_start'))
    const duration=z.coerce.number().int().min(15).max(120).parse(formData.get('duration_minutes')||30)
    const agenda=z.string().max(1200).parse(formData.get('agenda')||'')
    await enforceUserTextModeration(supabase,'connect.request',[agenda])
    const {data:result,error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'connect.create',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{
        market_response_id:marketResponse,
        operation_id:operation,
        requested_start:new Date(requestedStart).toISOString(),
        duration_minutes:duration,
        agenda
      }
    })
    if(error) throw error
    const sessionId=(result as any)?.session_id||null
    revalidatePath('/connect')
    if(operation)revalidatePath('/islemler/'+operation)
    if(marketResponse){
      const {data:r}=await supabase.from('market_responses').select('post_id').eq('id',marketResponse).maybeSingle()
      if(r?.post_id){
        await supabase.rpc('enqueue_system_job',{
          p_job_type:'ad.attribution.direct',
          p_payload:{event_type:'connect',subject_type:'market_post',subject_id:r.post_id,reference_id:String(sessionId||marketResponse)},
          p_idempotency_key:'ad-connect:'+String(sessionId||marketResponse),
          p_company:null,
          p_max_attempts:5
        })
        revalidatePath('/firsatlar/'+r.post_id)
      }
    }
  })
}

export async function respondConnectSession(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const session=z.string().uuid().parse(formData.get('session_id'))
    const decision=z.enum(['accept','decline']).parse(formData.get('decision'))
    const scheduledRaw=String(formData.get('scheduled_start')||'').trim()
    const scheduled=scheduledRaw?new Date(scheduledRaw).toISOString():null
    const duration=z.coerce.number().int().min(15).max(120).parse(formData.get('duration_minutes')||30)
    const meetingUrl=z.string().max(1000).parse(formData.get('meeting_url')||'')
    const responseNote=z.string().max(1200).parse(formData.get('response_note')||'')
    await enforceUserTextModeration(supabase,'connect.response',[responseNote])
    const {error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'connect.respond',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{
        session_id:session,decision,scheduled_start:scheduled,
        duration_minutes:duration,meeting_url:meetingUrl,response_note:responseNote
      }
    })
    if(error) throw error
    revalidatePath('/connect')
    revalidatePath('/connect/'+session)
  })
}

export async function updateConnectSessionDetails(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const session=z.string().uuid().parse(formData.get('session_id'))
    const scheduled=z.string().min(10).parse(formData.get('scheduled_start'))
    const duration=z.coerce.number().int().min(15).max(120).parse(formData.get('duration_minutes')||30)
    const meetingUrl=z.string().max(1000).parse(formData.get('meeting_url')||'')
    const {error}=await supabase.rpc('update_connect_session_details',{
      p_session:session,p_scheduled_start:new Date(scheduled).toISOString(),
      p_duration_minutes:duration,p_meeting_url:meetingUrl
    })
    if(error) throw error
    revalidatePath('/connect')
    revalidatePath('/connect/'+session)
  })
}

export async function cancelConnectSession(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const session=z.string().uuid().parse(formData.get('session_id'))
    const {error}=await supabase.rpc('cancel_connect_session',{p_session:session})
    if(error) throw error
    revalidatePath('/connect')
    revalidatePath('/connect/'+session)
  })
}

export async function completeConnectSession(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const session=z.string().uuid().parse(formData.get('session_id'))
    const {error}=await supabase.rpc('complete_connect_session',{p_session:session})
    if(error) throw error
    revalidatePath('/connect')
    revalidatePath('/connect/'+session)
  })
}

export async function createMarketJointOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const phase=z.enum(['initial','bafo']).parse(formData.get('phase')||'initial')
    const {error}=await supabase.rpc('create_market_joint_offer',{p_post:post,p_phase:phase})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
  })
}

export async function saveMarketJointOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const draft=z.string().uuid().parse(formData.get('draft_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const amount=z.coerce.number().positive().parse(formData.get('amount'))
    const currency=z.enum(['TRY','USD','EUR']).parse(formData.get('currency'))
    const leadRaw=String(formData.get('lead_time_days')||'').trim()
    const lead=leadRaw?z.coerce.number().int().min(0).max(3650).parse(leadRaw):null
    const note=z.string().max(4000).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'market.joint_offer',[note])
    const {error}=await supabase.rpc('save_market_joint_offer',{
      p_draft:draft,p_amount:amount,p_currency:currency,p_lead_time_days:lead,p_note:note
    })
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
  })
}

export async function submitMarketJointOfferForApproval(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const draft=z.string().uuid().parse(formData.get('draft_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('submit_market_joint_offer_for_approval',{p_draft:draft})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/notifications')
  })
}

export async function decideMarketJointOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const draft=z.string().uuid().parse(formData.get('draft_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const decision=z.enum(['approve','reject']).parse(formData.get('decision'))
    const note=z.string().max(2000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('decide_market_joint_offer',{p_draft:draft,p_decision:decision,p_note:note})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/notifications')
  })
}

export async function publishMarketJointOffer(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const draft=z.string().uuid().parse(formData.get('draft_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('publish_market_joint_offer',{p_draft:draft})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/firsatlar/'+post+'/karsilastir')
    revalidatePath('/teklifler')
  })
}

export async function requestMarketBafo(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const response=z.string().uuid().parse(formData.get('response_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const deadline=z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(formData.get('deadline'))
    const note=z.string().max(3000).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'market.bafo.request',[note])
    const {error}=await supabase.rpc('request_market_bafo',{p_response:response,p_deadline:deadline,p_note:note})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/firsatlar/'+post+'/karsilastir')
  })
}

export async function submitMarketBafo(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const response=z.string().uuid().parse(formData.get('response_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const amount=z.coerce.number().positive().parse(formData.get('amount'))
    const currency=z.enum(['TRY','USD','EUR']).parse(formData.get('currency'))
    const leadRaw=String(formData.get('lead_time_days')||'').trim()
    const lead=leadRaw?z.coerce.number().int().min(0).max(3650).parse(leadRaw):null
    const note=z.string().max(4000).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'market.bafo.submit',[note])
    const {error}=await supabase.rpc('submit_market_bafo',{
      p_response:response,p_amount:amount,p_currency:currency,p_lead_time_days:lead,p_note:note
    })
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/firsatlar/'+post+'/karsilastir')
    revalidatePath('/teklifler')
  })
}

export async function cancelMarketBafo(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const response=z.string().uuid().parse(formData.get('response_id'))
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('cancel_market_bafo',{p_response:response})
    if(error) throw error
    revalidatePath('/firsatlar/'+post)
    revalidatePath('/firsatlar/'+post+'/karsilastir')
  })
}


export async function updateCapabilityPassport(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(!['customer','provider'].includes(profile.role)) throw new Error('Firma hesabı gerekir.')
    const split=(name:string,max:number)=>String(formData.get(name)||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,max)
    const summary=z.string().max(2000).parse(formData.get('summary')||'')
    const capacity=z.string().max(2000).parse(formData.get('capacity_note')||'')
    const machinesRaw=z.string().max(12000).parse(formData.get('machines_text')||'')
    const machines=machinesRaw.split('\n').map(x=>x.trim()).filter(Boolean).slice(0,40).map(line=>{
      const [name,countRaw,note='']=line.split('|').map(x=>x.trim())
      const count=z.coerce.number().int().min(1).max(9999).parse(countRaw||'1')
      return {name:z.string().min(2).max(160).parse(name),count,note:z.string().max(500).parse(note)}
    })
    const capacityValueRaw=String(formData.get('capacity_value')||'').trim()
    const capacityValue=capacityValueRaw?z.coerce.number().positive().parse(capacityValueRaw):null
    const capacityUnit=z.string().max(60).parse(formData.get('capacity_unit')||'')
    const capacityPeriodRaw=String(formData.get('capacity_period')||'').trim()
    const capacityPeriod=capacityPeriodRaw?z.enum(['day','week','month','year']).parse(capacityPeriodRaw):null
    const shiftRaw=String(formData.get('shift_count')||'').trim()
    const shiftCount=shiftRaw?z.coerce.number().int().min(1).max(4).parse(shiftRaw):null
    const radiusRaw=String(formData.get('service_radius_km')||'').trim()
    const serviceRadius=radiusRaw?z.coerce.number().int().min(1).max(20000).parse(radiusRaw):null
    const minOrderNote=z.string().max(1000).parse(formData.get('minimum_order_note')||'')
    const {error}=await supabase.rpc('upsert_company_capability_passport_v2',{
      p_summary:summary,
      p_capabilities:split('capabilities',30),
      p_products_services:split('products_services',30),
      p_sectors:split('sectors',20),
      p_service_regions:split('service_regions',30),
      p_languages:split('languages',15),
      p_certifications:split('certifications',30),
      p_capacity_note:capacity,
      p_export_ready:formData.get('export_ready')==='on',
      p_open_to_sourcing:formData.get('open_to_sourcing')==='on',
      p_machines:machines,
      p_processes:split('processes',40),
      p_tolerances:split('tolerances',30),
      p_capacity_value:capacityValue,
      p_capacity_unit:capacityUnit||null,
      p_capacity_period:capacityPeriod,
      p_shift_count:shiftCount,
      p_service_radius_km:serviceRadius,
      p_minimum_order_note:minOrderNote
    })
    if(error) throw error
    revalidatePath('/firma')
    revalidatePath('/firma')
    revalidatePath('/firma')
  })
}

export async function adminUpsertCategoryVerification(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('compliance.manage')
    const company=z.string().uuid().parse(formData.get('company_id'))
    const category=z.string().min(2).max(120).parse(formData.get('category'))
    const status=z.enum(['pending','verified','failed','expired']).parse(formData.get('status'))
    const sourceMode=z.enum(['internal','manual','api']).parse(formData.get('source_mode')||'manual')
    const sourceProvider=z.string().min(2).max(100).parse(formData.get('source_provider')||'WEONDU')
    const evidence=z.string().max(2000).parse(formData.get('evidence_summary')||'')
    const expiresRaw=String(formData.get('expires_at')||'').trim()
    const expires=expiresRaw?new Date(expiresRaw).toISOString():null
    const {error}=await supabase.rpc('admin_upsert_category_verification',{
      p_company:company,p_category:category,p_status:status,p_source_mode:sourceMode,
      p_source_provider:sourceProvider,p_evidence_summary:evidence,p_expires_at:expires
    })
    if(error) throw error
    revalidatePath('/admin/dogrulama')
    revalidatePath('/firma')
    revalidatePath('/admin/onay-merkezi')
  })
}


export async function toggleDiscoverySave(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const itemType=z.enum(['market','job']).parse(formData.get('item_type'))
    const item=z.string().uuid().parse(formData.get('item_id'))
    const {error}=await supabase.rpc('toggle_discovery_save',{p_item_type:itemType,p_item:item})
    if(error)throw error
    revalidatePath('/kesfet')
  })
}

export async function toggleDiscoveryInterest(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const itemType=z.enum(['market','job']).parse(formData.get('item_type'))
    const item=z.string().uuid().parse(formData.get('item_id'))
    const {error}=await supabase.rpc('toggle_discovery_interest',{p_item_type:itemType,p_item:item})
    if(error)throw error
    revalidatePath('/kesfet')
  })
}


export async function adminSavePlatformCampaign(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const optionalNumber=(name:string)=>{
      const raw=String(formData.get(name)||'').trim()
      return raw===''?null:Number(raw)
    }
    const optionalInt=(name:string)=>{
      const raw=String(formData.get(name)||'').trim()
      return raw===''?null:z.coerce.number().int().parse(raw)
    }
    const optionalUuid=(name:string)=>{
      const raw=String(formData.get(name)||'').trim()
      return raw?z.string().uuid().parse(raw):null
    }
    const optionalDate=(name:string)=>{
      const raw=String(formData.get(name)||'').trim()
      if(!raw)return null
      const d=new Date(raw)
      if(Number.isNaN(d.getTime()))throw new Error('Geçersiz tarih.')
      return d.toISOString()
    }

    const campaignRaw=String(formData.get('campaign_id')||'').trim()
    const campaign=campaignRaw?z.string().uuid().parse(campaignRaw):null
    const name=z.string().trim().min(3).max(160).parse(formData.get('name'))
    const description=z.string().trim().max(2000).parse(formData.get('description')||'')
    const status=z.enum(['draft','scheduled','active','paused','ended']).parse(formData.get('status'))
    const audience=z.enum(['person','company']).parse(formData.get('audience_kind'))
    const scope=z.enum(['all','individual','company','sector','city','coupon','referral']).parse(formData.get('target_scope'))
    const benefit=z.enum([
      'subscription_discount_percent','subscription_fixed_price','free_period_days',
      'credit_grant','credit_bonus_percent','action_credit_discount_percent'
    ]).parse(formData.get('benefit_kind'))
    const currency=z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD')
    const actionCode=z.string().trim().max(100).parse(formData.get('action_code')||'')||null
    const targetSector=z.string().trim().max(160).parse(formData.get('target_sector')||'')
    const targetCity=z.string().trim().max(120).parse(formData.get('target_city')||'')
    const coupon=z.string().trim().max(80).parse(formData.get('coupon_code')||'')
    const referral=z.string().trim().max(120).parse(formData.get('referral_code')||'')
    const perTarget=z.coerce.number().int().min(1).max(100).parse(formData.get('per_target_limit')||1)
    const totalLimit=optionalInt('total_redemption_limit')
    const creditBudget=optionalInt('credit_budget_limit')
    const notes=z.string().trim().max(3000).parse(formData.get('notes')||'')

    const {error}=await supabase.rpc('admin_upsert_platform_campaign',{
      p_campaign:campaign,
      p_name:name,
      p_description:description||null,
      p_status:status,
      p_audience_kind:audience,
      p_target_scope:scope,
      p_benefit_kind:benefit,
      p_discount_percent:optionalNumber('discount_percent'),
      p_fixed_price:optionalNumber('fixed_price'),
      p_currency:currency,
      p_credit_amount:optionalInt('credit_amount'),
      p_credit_bonus_percent:optionalNumber('credit_bonus_percent'),
      p_free_days:optionalInt('free_days'),
      p_action_code:actionCode,
      p_target_user:optionalUuid('target_user_id'),
      p_target_company:optionalUuid('target_company_id'),
      p_target_sector:targetSector||null,
      p_target_city:targetCity||null,
      p_coupon_code:coupon||null,
      p_referral_code:referral||null,
      p_starts_at:optionalDate('starts_at'),
      p_ends_at:optionalDate('ends_at'),
      p_per_target_limit:perTarget,
      p_total_redemption_limit:totalLimit,
      p_credit_budget_limit:creditBudget,
      p_auto_apply:formData.get('auto_apply')==='on',
      p_notes:notes||null
    })
    if(error)throw error
    revalidatePath('/admin/platform-sahibi/kampanyalar')
  })
}

export async function adminSetPlatformCampaignStatus(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const campaign=z.string().uuid().parse(formData.get('campaign_id'))
    const status=z.enum(['draft','scheduled','active','paused','ended']).parse(formData.get('status'))
    const {error}=await supabase.rpc('admin_set_platform_campaign_status',{p_campaign:campaign,p_status:status})
    if(error)throw error
    revalidatePath('/admin/platform-sahibi/kampanyalar')
  })
}

export async function adminGrantCustomerCredits(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const targetValue=z.string().min(10).parse(formData.get('target'))
    const [kind,id]=targetValue.split(':',2)
    const targetKind=z.enum(['person','company']).parse(kind)
    const target=z.string().uuid().parse(id)
    const credits=z.coerce.number().int().min(1).max(10000000).parse(formData.get('credits'))
    const purpose=z.enum(['incentive','reward','compensation','campaign','other']).parse(formData.get('purpose'))
    const reason=z.string().trim().min(3).max(1000).parse(formData.get('reason'))
    const campaignRaw=String(formData.get('campaign_id')||'').trim()
    const campaign=campaignRaw?z.string().uuid().parse(campaignRaw):null
    const {error}=await supabase.rpc('admin_grant_customer_credits',{
      p_target_kind:targetKind,p_target:target,p_credits:credits,p_purpose:purpose,p_reason:reason,p_campaign:campaign
    })
    if(error)throw error
    revalidatePath('/admin/platform-sahibi/kampanyalar')
    revalidatePath('/cuzdan')
    revalidatePath('/firma')
  })
}

export async function adminApplyCampaignToTarget(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const campaign=z.string().uuid().parse(formData.get('campaign_id'))
    const targetValue=z.string().min(10).parse(formData.get('target'))
    const [kind,id]=targetValue.split(':',2)
    const targetKind=z.enum(['person','company']).parse(kind)
    const target=z.string().uuid().parse(id)
    const note=z.string().trim().max(1000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_apply_campaign_to_target',{
      p_campaign:campaign,p_target_kind:targetKind,p_target:target,p_note:note||null
    })
    if(error)throw error
    revalidatePath('/admin/platform-sahibi/kampanyalar')
    revalidatePath('/cuzdan')
    revalidatePath('/firma')
  })
}
