'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {requireUser} from '@/lib/auth'

const targetSchema=z.enum(['content_post','content_comment','message','market_post','job_posting','profile','other'])
const reasonSchema=z.enum(['profanity','insult','threat','violence','hate','sexual_harassment','spam','fraud','other'])

export async function reportModerationTarget(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const targetType=targetSchema.parse(formData.get('target_type'))
    const targetRaw=String(formData.get('target_id')||'').trim()
    const targetId=targetRaw?z.string().uuid().parse(targetRaw):null
    const reason=reasonSchema.parse(formData.get('reason'))
    const details=z.string().trim().max(1500).parse(formData.get('details')||'')
    const {error}=await supabase.rpc('report_moderation_target',{
      p_target_type:targetType,p_target_id:targetId,p_reason:reason,p_details:details||null
    })
    if(error)throw error
  })
}

export async function adminReviewModerationEvent(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('moderation.manage')
    const event=z.string().uuid().parse(formData.get('event_id'))
    const decision=z.enum(['uphold','dismiss']).parse(formData.get('decision'))
    const note=z.string().trim().max(1500).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('admin_review_moderation_event',{
      p_event:event,p_decision:decision,p_note:note
    })
    if(error)throw error
    revalidatePath('/admin/moderasyon')
  })
}
