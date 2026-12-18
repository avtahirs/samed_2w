'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {runAction,type ActionResult} from '@/lib/action-errors'

const ownerSchema=z.enum(['person','company'])
const taxStatusSchema=z.enum(['business','consumer'])
const countryScopeSchema=z.enum(['turkiye','abroad'])

export async function saveBillingProfile(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const owner=ownerSchema.parse(formData.get('owner_kind'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null
    const countryScope=countryScopeSchema.parse(formData.get('billing_country_scope')||'turkiye')
    const customerTaxStatus=owner==='company'
      ?'business'
      :taxStatusSchema.parse(formData.get('customer_tax_status')||'consumer')
    const {error}=await supabase.rpc('save_billing_profile_tax_v2',{
      p_owner_kind:owner,
      p_company:company,
      p_legal_name:z.string().trim().min(2).max(240).parse(formData.get('legal_name')),
      p_tax_number:z.string().trim().max(30).parse(formData.get('tax_number')||''),
      p_tax_office:z.string().trim().max(120).parse(formData.get('tax_office')||''),
      p_address:z.string().trim().max(1000).parse(formData.get('address')||''),
      p_city:z.string().trim().max(120).parse(formData.get('city')||''),
      p_country:z.string().trim().min(2).max(120).parse(formData.get('country')||'TÜRKİYE'),
      p_billing_email:z.string().trim().email().max(320).parse(formData.get('billing_email')),
      p_billing_country_scope:countryScope,
      p_customer_tax_status:customerTaxStatus,
      p_foreign_vat_number:z.string().trim().max(80).parse(formData.get('foreign_vat_number')||'')
    })
    if(error)throw error
    revalidatePath('/cuzdan')
  })
}

export async function createZeroCreditOrder(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const owner=ownerSchema.parse(formData.get('owner_kind'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const company=companyRaw?z.string().uuid().parse(companyRaw):null
    const operationKey=z.string().trim().min(16).max(120).parse(formData.get('operation_key'))
    const {error}=await supabase.rpc('create_zero_credit_order',{
      p_owner_kind:owner,
      p_company:company,
      p_package_code:z.string().trim().min(2).max(80).parse(formData.get('package_code')),
      p_payment_method:z.string().trim().min(2).max(80).parse(formData.get('payment_method')),
      p_operation_key:operationKey
    })
    if(error)throw error
    revalidatePath('/cuzdan')
    revalidatePath('/dashboard')
    revalidatePath('/tanitim')
  })
}
