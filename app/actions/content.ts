'use server'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { z } from 'zod'
import { runAction, type ActionResult } from '@/lib/action-errors'
import { enforceUserTextModeration } from '@/lib/moderation'
import { requireRole, requireUser } from '@/lib/auth'
import { validatedStoredMedia } from '@/lib/security'

const kindSchema=z.enum(['insight','how_to','technology','career','opportunity','case'])

function related(value:FormDataEntryValue|null){
  const raw=String(value||'').trim()
  if(!raw)return {market:null,job:null}
  const [type,id]=raw.split(':',2)
  const uuid=z.string().uuid().parse(id)
  if(type==='market')return {market:uuid,job:null}
  if(type==='job')return {market:null,job:uuid}
  throw new Error('Geçersiz fırsat bağlantısı')
}

export async function createContentPost(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile,user}=await requireRole('customer','provider','professional')
    const kind=kindSchema.parse(formData.get('content_kind'))
    const title=z.string().min(3).max(180).parse(formData.get('title'))
    const body=z.string().min(10).max(5000).parse(formData.get('body'))
    await enforceUserTextModeration(supabase,'content.post',[title,body])
    const target=related(formData.get('related'))
    if(profile.role==='professional'&&(target.market||target.job))throw new Error('Profesyonel gönderiye şirket fırsatı bağlanamaz.')
    const {paths,types}=await validatedStoredMedia(formData,user.id,supabase,'content-media')
    const {data:id,error}=await supabase.rpc('create_content_post_v3',{
      p_content_kind:kind,p_title:title,p_body:body,
      p_related_market_post:target.market,p_related_job:target.job,
      p_media_paths:paths,p_media_types:types
    })
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/gonderilerim')
    redirect('/akis?created='+id)
  })
}

export async function toggleContentSave(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('toggle_content_save',{p_post:post})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/kaydedilenler')
  })
}

export async function withdrawContentPost(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('withdraw_content_post',{p_post:post})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/kaydedilenler')
  })
}


export async function toggleContentFollow(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('toggle_content_follow',{p_post:post})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/akis/'+post)
  })
}


export async function toggleContentLike(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const {error}=await supabase.rpc('toggle_content_like',{p_post:post})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/akis/'+post)
  })
}

export async function createContentComment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const body=z.string().min(1).max(1200).parse(formData.get('body'))
    await enforceUserTextModeration(supabase,'content.comment',[body])
    const {error}=await supabase.rpc('create_content_comment',{p_post:post,p_body:body})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/akis/'+post)
  })
}

export async function updateContentComment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const comment=z.string().uuid().parse(formData.get('comment_id'))
    const body=z.string().min(1).max(1200).parse(formData.get('body'))
    await enforceUserTextModeration(supabase,'content.comment.edit',[body])
    const {error}=await supabase.rpc('update_content_comment',{p_comment:comment,p_body:body})
    if(error)throw error
    revalidatePath('/akis/'+post)
  })
}

export async function deleteContentComment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const comment=z.string().uuid().parse(formData.get('comment_id'))
    const {error}=await supabase.rpc('delete_content_comment',{p_comment:comment})
    if(error)throw error
    revalidatePath('/akis')
    revalidatePath('/akis/'+post)
  })
}

export async function sendContentPost(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const target=z.string().min(1).max(120).parse(formData.get('target'))
    const note=z.string().max(500).optional().parse(String(formData.get('note')||'').trim()||undefined)
    await enforceUserTextModeration(supabase,'content.send',[note])
    const {error}=await supabase.rpc('send_content_post',{p_post:post,p_target:target,p_note:note||null})
    if(error)throw error
    revalidatePath('/notifications')
    revalidatePath('/akis/'+post)
    redirect('/akis/'+post+'?sent=1')
  })
}

export async function reportContentPost(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const post=z.string().uuid().parse(formData.get('post_id'))
    const reason=z.enum(['spam','misleading','inappropriate','scam','rights','profanity','insult','threat','violence','hate','sexual_harassment','other']).parse(formData.get('reason'))
    const details=z.string().max(1200).optional().parse(String(formData.get('details')||'').trim()||undefined)
    if(['profanity','insult','threat','violence','hate','sexual_harassment'].includes(reason)){
      const {error}=await supabase.rpc('report_moderation_target',{
        p_target_type:'content_post',p_target_id:post,p_reason:reason,p_details:details||null
      })
      if(error)throw error
    }else{
      const {error}=await supabase.rpc('report_content_post',{p_post:post,p_reason:reason,p_details:details||null})
      if(error)throw error
    }
    redirect('/akis/'+post+'?reported=1')
  })
}
