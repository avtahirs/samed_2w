'use server'
import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {runAction,type ActionResult} from '@/lib/action-errors'

const uid=z.string().uuid()

const bool=(f:FormData,n:string)=>f.get(n)==='on'
const nullable=(v:FormDataEntryValue|null)=>String(v||'').trim()||null

export async function saveCompanyTransactionPolicy(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const idRaw=nullable(formData.get('policy_id'))
    const payload={
      id:idRaw?uid.parse(idRaw):null,
      name:z.string().trim().min(2).max(160).parse(formData.get('name')),
      description:z.string().trim().max(2000).parse(formData.get('description')||''),
      module_code:z.enum(['all','market','service','rental','transfer']).parse(formData.get('module_code')),
      gate_mode:z.enum(['before_execution','before_completion']).parse(formData.get('gate_mode')),
      priority:z.coerce.number().int().min(1).max(1000).parse(formData.get('priority')||100),
      amount_min:nullable(formData.get('amount_min')),
      amount_currency:nullable(formData.get('amount_currency')),
      high_value_only:bool(formData,'high_value_only'),
      new_counterparty_only:bool(formData,'new_counterparty_only'),
      hs_prefix:nullable(formData.get('hs_prefix')),
      country_match:nullable(formData.get('country_match')),
      require_manager:bool(formData,'require_manager'),
      require_budget:bool(formData,'require_budget'),
      require_legal:bool(formData,'require_legal'),
      require_final:bool(formData,'require_final'),
      manager_user_id:nullable(formData.get('manager_user_id')),
      budget_user_id:nullable(formData.get('budget_user_id')),
      legal_user_id:nullable(formData.get('legal_user_id')),
      final_user_id:nullable(formData.get('final_user_id')),
      required_compliance_checks:formData.getAll('compliance_checks').map(String),
      require_trust_clear:bool(formData,'require_trust_clear'),
      require_shared_document:bool(formData,'require_shared_document'),
      document_instruction:z.string().trim().max(1000).parse(formData.get('document_instruction')||''),
      is_active:formData.get('is_active')!=='off'
    }
    const {error}=await supabase.rpc('save_company_transaction_policy',{p_payload:payload})
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function setCompanyTransactionPolicyActive(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const policy=uid.parse(formData.get('policy_id'))
    const active=z.enum(['true','false']).parse(formData.get('active'))==='true'
    const {error}=await supabase.rpc('set_company_transaction_policy_active',{p_policy:policy,p_active:active})
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function syncTransactionPolicies(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const operation=uid.parse(formData.get('operation_id'))
    const {error}=await supabase.rpc('sync_my_transaction_policies',{p_operation:operation})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/islemler/onay-bekleyenler')
  })
}
