'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {runAction,type ActionResult} from '@/lib/action-errors'

const handleSchema=z.string().trim().min(3).max(32)
const reservedIdSchema=z.string().trim().toUpperCase().regex(/^[KC]000000(?:0[1-9]|[1-9][0-9])$/)

export async function updateMyWeonduHandle(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const handle=handleSchema.parse(formData.get('weondu_handle'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null
    const {error}=await supabase.rpc('set_my_weondu_handle',{
      p_handle:handle,
      p_company:company
    })
    if(error)throw error
    revalidatePath('/settings')
    revalidatePath('/firma')
    revalidatePath('/work/profile')
    if(company)revalidatePath('/sirket/'+company)
  })
}

export async function ownerAssignReservedWeonduId(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const weonduId=reservedIdSchema.parse(formData.get('weondu_id'))
    const targetValue=String(formData.get('target')||'').trim()
    const label=z.string().trim().max(200).parse(formData.get('label')||'')
    const handle=z.string().trim().max(32).parse(formData.get('weondu_handle')||'')

    let targetType:'user'|'company'|'reserved'='reserved'
    let target:string|null=null
    if(targetValue){
      const [kind,id]=targetValue.split(':',2)
      targetType=z.enum(['user','company']).parse(kind)
      target=z.string().uuid().parse(id)
    }
    if(weonduId.startsWith('C')&&targetType==='user'){
      throw new Error('C ile başlayan rezerve ID yalnız şirket veya kurumsal hesaplara atanabilir.')
    }

    const {error}=await supabase.rpc('owner_assign_reserved_weondu_id',{
      p_weondu_id:weonduId,
      p_target_type:targetType,
      p_target:target,
      p_label:label||null,
      p_handle:handle||null
    })
    if(error)throw error
    revalidatePath('/admin/platform-sahibi/weondu-kimlikleri')
    revalidatePath('/settings')
    revalidatePath('/firma')
  })
}


export async function updateIdentityImage(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireUser()
    const imagePath=z.string().trim().max(700).parse(formData.get('image_path')||'')
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null

    let oldPath:string|null=null
    if(company){
      const {data:row}=await supabase.from('companies').select('logo_path').eq('id',company).maybeSingle()
      oldPath=row?.logo_path||null
    }else{
      const {data:row}=await supabase.from('profiles').select('profile_image_path').eq('id',user.id).maybeSingle()
      oldPath=row?.profile_image_path||null
    }

    const {error}=await supabase.rpc('set_my_identity_image',{
      p_path:imagePath||null,
      p_company:company
    })
    if(error)throw error

    if(oldPath && oldPath!==imagePath && oldPath.startsWith(user.id+'/')){
      await supabase.storage.from('profile-media').remove([oldPath])
    }

    revalidatePath('/settings')
    revalidatePath('/work/profile')
    revalidatePath('/work/profile/edit')
    revalidatePath('/firma')
    revalidatePath('/dashboard')
    if(company)revalidatePath('/sirket/'+company)
  })
}
