'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requireUser} from '@/lib/auth'
import {enforceUserTextModeration} from '@/lib/moderation'

export async function createTrustEndorsement(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(profile.role==='admin')throw new Error('Platform yönetim hesabı referans veremez.')
    const targetType=z.enum(['company','professional']).parse(formData.get('target_type'))
    const target=z.string().uuid().parse(formData.get('target_id'))
    const kind=z.enum(['recommendation','capability','relationship']).parse(formData.get('kind'))
    const relationship=z.enum(['customer','supplier','partner','employer','colleague','advisor','other']).parse(formData.get('relationship_type'))
    const capability=z.string().max(100).parse(formData.get('capability')||'')
    const note=z.string().max(700).parse(formData.get('note')||'')
    await enforceUserTextModeration(supabase,'trust.endorsement',[capability,note])
    const {error}=await supabase.rpc('create_trust_endorsement',{
      p_target_type:targetType,p_target:target,p_kind:kind,p_capability:capability||null,
      p_relationship_type:relationship,p_note:note||null
    })
    if(error)throw error
    revalidatePath(targetType==='company'?'/sirket/'+target:'/work/professionals/'+target)
  })
}

export async function revokeTrustEndorsement(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const endorsement=z.string().uuid().parse(formData.get('endorsement_id'))
    const targetType=z.enum(['company','professional']).parse(formData.get('target_type'))
    const target=z.string().uuid().parse(formData.get('target_id'))
    const {error}=await supabase.rpc('revoke_trust_endorsement',{p_endorsement:endorsement})
    if(error)throw error
    revalidatePath(targetType==='company'?'/sirket/'+target:'/work/professionals/'+target)
  })
}

export async function setProfessionalProfileVisibility(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(profile.role==='admin')throw new Error('Platform yönetim hesabı profesyonel profil kullanamaz.')
    const visibility=z.enum(['private','network','public']).parse(formData.get('visibility'))
    const {error}=await supabase.rpc('set_professional_profile_visibility',{p_visibility:visibility})
    if(error)throw error
    revalidatePath('/work/profile')
  })
}
