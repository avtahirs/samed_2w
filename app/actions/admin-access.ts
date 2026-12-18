'use server'
import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {DELEGABLE_PLATFORM_ADMIN_PERMISSIONS,requirePlatformOwnerUnlocked} from '@/lib/platform-admin'

export async function ownerSetPlatformAdminAccess(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformOwnerUnlocked()
    const user=z.string().uuid().parse(formData.get('user_id'))
    const note=z.string().trim().max(1000).parse(formData.get('note')||'')
    const expiryRaw=String(formData.get('expires_at')||'').trim()
    const expiresAt=expiryRaw?new Date(expiryRaw).toISOString():null
    const permissions=formData.getAll('permissions').map(String)
    const active=permissions.length>0
    const allowed=new Set<string>(DELEGABLE_PLATFORM_ADMIN_PERMISSIONS)
    if(permissions.some(x=>!allowed.has(x)))throw new Error('Geçersiz yönetim yetkisi.')
    const {error}=await supabase.rpc('owner_set_platform_admin_access',{
      p_user:user,p_permissions:permissions,p_active:active,p_expires_at:expiresAt,p_note:note
    })
    if(error)throw error

    revalidatePath('/admin/yetkiler')
    revalidatePath('/admin')
    return
  })
}
