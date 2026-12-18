'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requireUser} from '@/lib/auth'
import {requirePlatformAdmin} from '@/lib/platform-admin'

export async function startEkycVerification(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const {data,error}=await supabase.rpc('create_ekyc_session')
    if(error)throw error
    const row=(data as any[])?.[0]
    if(!row)throw new Error('Kimlik doğrulama oturumu oluşturulamadı.')
    revalidatePath('/dashboard')
    return
  })
}

export async function cancelEkycVerification(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const session=z.string().uuid().parse(formData.get('session_id'))
    const {error}=await supabase.rpc('cancel_my_ekyc_session',{p_session:session})
    if(error)throw error
    revalidatePath('/dashboard')
  })
}

export async function adminUpdateEkycSettings(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,can}=await requirePlatformAdmin('compliance.manage')
    if(!can('compliance.manage'))throw new Error('Bu işlem için doğrulama yönetimi yetkisi gerekir.')

    const providerCode=z.string().trim().min(2).max(80).parse(formData.get('provider_code'))
    const providerLabel=z.string().trim().max(160).parse(formData.get('provider_label')||'')
    const environment=z.enum(['sandbox','production']).parse(formData.get('environment'))
    const ttl=z.coerce.number().int().min(5).max(180).parse(formData.get('session_ttl_minutes'))
    const enabled=formData.get('enabled')==='on'
    const requireNfc=formData.get('require_nfc')==='on'
    const requireLiveness=formData.get('require_liveness')==='on'
    const requireFaceMatch=formData.get('require_face_match')==='on'

    const {error}=await supabase.rpc('admin_update_ekyc_settings',{
      p_provider_code:providerCode,
      p_provider_label:providerLabel||null,
      p_enabled:enabled,
      p_environment:environment,
      p_require_nfc:requireNfc,
      p_require_liveness:requireLiveness,
      p_require_face_match:requireFaceMatch,
      p_session_ttl_minutes:ttl
    })
    if(error)throw error
    revalidatePath('/admin/dogrulama')
    revalidatePath('/dashboard')
  })
}
