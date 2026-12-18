'use server'
import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {runAction,type ActionResult} from '@/lib/action-errors'

const uid=z.string().uuid()
const actionCode=z.enum([
  'trade_accept','approval_manager','approval_budget','approval_legal',
  'approval_final','milestone_confirm','transaction_complete'
])
const currency=z.enum(['TRY','USD','EUR','GBP'])

export async function saveFinancialAuthority(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const unlimited=formData.get('unlimited')==='on'
    const maxRaw=String(formData.get('max_amount')||'').trim()
    const max=unlimited?null:z.coerce.number().positive().parse(maxRaw)
    const {error}=await supabase.rpc('save_company_financial_authority',{
      p_user:uid.parse(formData.get('user_id')),
      p_action:actionCode.parse(formData.get('action_code')),
      p_currency:currency.parse(formData.get('currency')),
      p_max_amount:max,
      p_unlimited:unlimited
    })
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function removeFinancialAuthority(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const {error}=await supabase.rpc('remove_company_financial_authority',{
      p_user:uid.parse(formData.get('user_id')),
      p_action:actionCode.parse(formData.get('action_code')),
      p_currency:currency.parse(formData.get('currency'))
    })
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function setFinancialAuthorityMatrixEnabled(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const enabled=z.enum(['true','false']).parse(formData.get('enabled'))==='true'
    const {error}=await supabase.rpc('set_company_financial_authority_enabled',{p_enabled:enabled})
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}
