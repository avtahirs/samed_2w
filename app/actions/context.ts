'use server'

import {revalidatePath} from 'next/cache'
import {redirect} from 'next/navigation'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'

function safeReturnPath(value:FormDataEntryValue|null){
  const raw=String(value||'/dashboard').trim()
  if(!raw.startsWith('/')||raw.startsWith('//')||raw.includes('\\'))return '/dashboard'
  return raw
}

export async function setActingContext(formData:FormData){
  const {supabase}=await requireUser()
  const raw=String(formData.get('company_id')||'personal')
  const companyId=raw==='personal'?null:z.string().uuid().parse(raw)

  const {error}=await supabase.rpc('set_active_context',{p_company:companyId})
  if(error)throw error

  revalidatePath('/', 'layout')
  redirect(safeReturnPath(formData.get('return_to')))
}
