'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requireUser} from '@/lib/auth'
import {requirePlatformAdmin,requirePlatformOwner} from '@/lib/platform-admin'

const productSchema=z.enum(['boost','targeted','sponsorship'])
const ownerSchema=z.enum(['company','person'])
const objectiveSchema=z.enum(['visibility','qualified_visit','connect','offer','application','transaction'])
const placementSchema=z.enum(['discover','feed','search','work'])

function csv(value:FormDataEntryValue|null,max=30){
  return String(value||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,max)
}
function subject(value:FormDataEntryValue|null){
  const raw=String(value||'').trim()
  const [type,id]=raw.split(':',2)
  const subjectType=z.enum(['market_post','content_post','job_posting','company','professional_profile']).parse(type)
  return {subjectType,subjectId:z.string().uuid().parse(id)}
}
function placements(formData:FormData){
  const values=formData.getAll('placements').map(String)
  if(!values.length)throw new Error('En az bir gösterim alanı seçin.')
  return values.map(x=>placementSchema.parse(x))
}

export async function createAdvertisingCampaign(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const product=productSchema.parse(formData.get('product_code'))
    const owner=ownerSchema.parse(formData.get('owner_kind'))
    const target=subject(formData.get('subject'))
    const name=z.string().trim().min(3).max(160).parse(formData.get('name'))
    const objective=objectiveSchema.parse(formData.get('objective'))
    const days=z.coerce.number().int().min(1).max(365).parse(formData.get('days'))
    const budgetRaw=String(formData.get('budget_credits')||'').trim()
    const budget=budgetRaw?z.coerce.number().int().min(1).max(10000000).parse(budgetRaw):0
    const {error}=await supabase.rpc('create_ad_campaign',{
      p_product_code:product,
      p_owner_kind:owner,
      p_subject_type:target.subjectType,
      p_subject_id:target.subjectId,
      p_name:name,
      p_objective:objective,
      p_placements:placements(formData),
      p_days:days,
      p_budget_credits:budget,
      p_target_countries:csv(formData.get('target_countries')),
      p_target_cities:csv(formData.get('target_cities')),
      p_target_sectors:csv(formData.get('target_sectors')),
      p_target_categories:csv(formData.get('target_categories')),
      p_target_keywords:csv(formData.get('target_keywords'))
    })
    if(error)throw error
    revalidatePath('/tanitim')
    revalidatePath('/kesfet')
    revalidatePath('/akis')
  })
}

export async function setAdvertisingCampaignState(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const campaign=z.string().uuid().parse(formData.get('campaign_id'))
    const action=z.enum(['pause','resume','cancel']).parse(formData.get('campaign_action'))
    const {error}=await supabase.rpc('set_ad_campaign_state',{p_campaign:campaign,p_action:action})
    if(error)throw error
    revalidatePath('/tanitim')
    revalidatePath('/kesfet')
    revalidatePath('/akis')
  })
}

export async function recordAdvertisingEvent(campaign:string,eventType:'impression'|'qualified_click'|'profile_view'|'save'|'connect'|'offer'|'accept'|'application'|'transaction',surface:'discover'|'feed'|'search'|'work'|'direct'|'transaction'){
  const {supabase}=await requireUser()
  const id=z.string().uuid().parse(campaign)
  const type=z.enum(['impression','qualified_click','profile_view','save','connect','offer','accept','application','transaction']).parse(eventType)
  const place=z.enum(['discover','feed','search','work','direct','transaction']).parse(surface)
  await supabase.rpc('record_ad_event',{p_campaign:id,p_event_type:type,p_surface:place,p_metadata:{}})
}

export async function adminReviewAdvertisingCampaign(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('advertising.manage')
    const campaign=z.string().uuid().parse(formData.get('campaign_id'))
    const decision=z.enum(['approve','reject']).parse(formData.get('decision'))
    const note=z.string().trim().max(2000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_review_ad_campaign',{p_campaign:campaign,p_decision:decision,p_note:note})
    if(error)throw error
    revalidatePath('/admin/reklam')
    revalidatePath('/kesfet')
    revalidatePath('/akis')
  })
}

export async function adminUpdateAdvertisingSettings(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwner()
    const {error}=await supabase.rpc('admin_update_advertising_settings',{
      p_mode:z.enum(['preview','commercial']).parse(formData.get('mode')),
      p_sponsored_share:z.coerce.number().int().min(1).max(30).parse(formData.get('sponsored_share')),
      p_frequency_cap:z.coerce.number().int().min(1).max(20).parse(formData.get('frequency_cap')),
      p_review_threshold:z.coerce.number().int().min(1).max(10000000).parse(formData.get('review_threshold')),
      p_quality_floor:z.coerce.number().int().min(0).max(100).parse(formData.get('quality_floor')),
      p_attribution_days:z.coerce.number().int().min(1).max(90).parse(formData.get('attribution_days')),
      p_max_active:z.coerce.number().int().min(1).max(100).parse(formData.get('max_active'))
    })
    if(error)throw error
    revalidatePath('/admin/reklam')
  })
}

export async function adminUpdateAdvertisingProduct(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwner()
    const {error}=await supabase.rpc('admin_update_advertising_product',{
      p_code:productSchema.parse(formData.get('code')),
      p_base_credits:z.coerce.number().int().min(1).max(1000000).parse(formData.get('base_credits')),
      p_min_budget:z.coerce.number().int().min(1).max(10000000).parse(formData.get('min_budget')),
      p_max_budget:z.coerce.number().int().min(1).max(10000000).parse(formData.get('max_budget')),
      p_min_days:z.coerce.number().int().min(1).max(365).parse(formData.get('min_days')),
      p_max_days:z.coerce.number().int().min(1).max(365).parse(formData.get('max_days')),
      p_requires_review:formData.get('requires_review')==='on',
      p_is_active:formData.get('is_active')==='on'
    })
    if(error)throw error
    revalidatePath('/admin/reklam')
    revalidatePath('/tanitim')
  })
}


export async function adminRecordAdvertisingPayment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('advertising.manage')
    const {error}=await supabase.rpc('admin_record_advertising_payment',{
      p_campaign:z.string().uuid().parse(formData.get('campaign_id')),
      p_amount:z.coerce.number().positive().max(999999999999).parse(formData.get('amount')),
      p_currency:z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD'),
      p_note:z.string().trim().max(1000).parse(formData.get('note')||'')
    })
    if(error)throw error
    revalidatePath('/admin/reklam')
    revalidatePath('/admin/raporlar')
  })
}

export async function adminRecordPersonalCreditPurchase(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwner()
    const {error}=await supabase.rpc('admin_record_personal_credit_purchase',{
      p_user:z.string().uuid().parse(formData.get('user_id')),
      p_credits:z.coerce.number().int().min(1).max(10000000).parse(formData.get('credits')),
      p_amount:z.coerce.number().positive().max(999999999999).parse(formData.get('amount')),
      p_currency:z.string().trim().toUpperCase().regex(/^[A-Z]{3}$/).parse(formData.get('currency')||'USD'),
      p_note:z.string().trim().max(1000).parse(formData.get('note')||'')
    })
    if(error)throw error
    revalidatePath('/admin/reklam')
    revalidatePath('/tanitim')
  })
}
