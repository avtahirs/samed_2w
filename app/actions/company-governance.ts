'use server'
import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {runAction,type ActionResult} from '@/lib/action-errors'

const uid=z.string().uuid()
const permission=z.enum([
  'trade.create','trade.respond','trade.accept',
  'transaction.view','transaction.operate','transaction.confirm','transaction.dispute',
  'approval.manager','approval.budget','approval.legal','approval.final',
  'compliance.view','finance.view'
])
const financialAction=z.enum([
  'trade_accept','approval_manager','approval_budget','approval_legal',
  'approval_final','milestone_confirm','transaction_complete'
])
const currency=z.enum(['TRY','USD','EUR','GBP'])

function iso(value:FormDataEntryValue|null){
  const raw=String(value||'').trim()
  if(!raw)return ''
  const d=new Date(raw)
  if(Number.isNaN(d.getTime()))throw new Error('Geçerli tarih/saat girin.')
  return d.toISOString()
}

export async function createCompanyDelegation(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const permissions=formData.getAll('permissions').map(String).map(x=>permission.parse(x))
    const financial:any[]=[]
    for(let i=1;i<=3;i++){
      const actionRaw=String(formData.get('financial_action_'+i)||'').trim()
      if(!actionRaw)continue
      const unlimited=formData.get('financial_unlimited_'+i)==='on'
      const amountRaw=String(formData.get('financial_amount_'+i)||'').trim()
      financial.push({
        action_code:financialAction.parse(actionRaw),
        currency:currency.parse(formData.get('financial_currency_'+i)),
        max_amount:unlimited?null:z.coerce.number().positive().parse(amountRaw),
        is_unlimited:unlimited
      })
    }
    const payload={
      delegator_user_id:uid.parse(formData.get('delegator_user_id')),
      delegate_user_id:uid.parse(formData.get('delegate_user_id')),
      starts_at:iso(formData.get('starts_at')),
      ends_at:iso(formData.get('ends_at')),
      reason:z.string().trim().min(5).max(1000).parse(formData.get('reason')),
      permissions,
      financial
    }
    const {error}=await supabase.rpc('save_company_delegation',{p_payload:payload})
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function revokeCompanyDelegation(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const {error}=await supabase.rpc('revoke_company_delegation',{
      p_delegation:uid.parse(formData.get('delegation_id'))
    })
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function setCompanyFourEyes(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const enabled=formData.get('enabled')==='on'
    const {error}=await supabase.rpc('set_company_four_eyes_settings',{
      p_enabled:enabled,
      p_trade_accept:formData.get('trade_accept')==='on',
      p_internal_approval:formData.get('internal_approval')==='on',
      p_milestone_confirm:formData.get('milestone_confirm')==='on',
      p_transaction_complete:formData.get('transaction_complete')==='on'
    })
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}
