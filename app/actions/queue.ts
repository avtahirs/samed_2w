'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requirePlatformAdmin} from '@/lib/platform-admin'

export async function adminRetrySystemJob(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('queue.manage')
    const job=z.string().uuid().parse(formData.get('job_id'))
    const {error}=await supabase.rpc('admin_retry_system_job',{p_job:job})
    if(error)throw error
    revalidatePath('/admin/kuyruk')
  })
}

export async function adminCancelSystemJob(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('queue.manage')
    const job=z.string().uuid().parse(formData.get('job_id'))
    const {error}=await supabase.rpc('admin_cancel_system_job',{p_job:job})
    if(error)throw error
    revalidatePath('/admin/kuyruk')
  })
}
