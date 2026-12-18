'use server'
import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {requireUser} from '@/lib/auth'
import {runAction,type ActionResult} from '@/lib/action-errors'

const uid=z.string().uuid()
const functionalRole=z.enum(['manager','procurement','budget_owner','legal_compliance','finance','operations','final_authority'])

export async function inviteExistingCompanyMember(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const email=z.string().email().parse(formData.get('email'))
    const {error}=await supabase.rpc('invite_existing_user_to_company',{p_email:email})
    if(error)throw error
    revalidatePath('/firma')
  })
}

export async function respondCompanyMemberInvite(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const invite=uid.parse(formData.get('invite_id'))
    const decision=z.enum(['accept','reject']).parse(formData.get('decision'))
    const {error}=await supabase.rpc('respond_company_member_invite',{p_invite:invite,p_decision:decision})
    if(error)throw error
    revalidatePath('/onboarding')
    revalidatePath('/firma')
    revalidatePath('/notifications')
  })
}

export async function cancelCompanyMemberInvite(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const invite=uid.parse(formData.get('invite_id'))
    const {error}=await supabase.rpc('cancel_company_member_invite',{p_invite:invite})
    if(error)throw error
    revalidatePath('/firma')
  })
}

export async function setCompanyMemberRoles(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const userId=uid.parse(formData.get('user_id'))
    const roles=formData.getAll('roles').map(String).map(x=>functionalRole.parse(x))
    const {error}=await supabase.rpc('set_company_member_function_roles',{p_user:userId,p_roles:roles})
    if(error)throw error
    revalidatePath('/firma')
    revalidatePath('/islemler')
  })
}

export async function setCompanyMemberAdmin(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const userId=uid.parse(formData.get('user_id'))
    const makeAdmin=z.enum(['true','false']).parse(formData.get('make_admin'))==='true'
    const {error}=await supabase.rpc('set_company_member_admin',{p_user:userId,p_make_admin:makeAdmin})
    if(error)throw error
    revalidatePath('/firma')
  })
}

export async function removeCompanyMember(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireUser()
    const userId=uid.parse(formData.get('user_id'))
    const confirm=z.literal('REMOVE').parse(String(formData.get('confirm')||''))
    void confirm
    const {error}=await supabase.rpc('remove_company_member',{p_user:userId})
    if(error)throw error
    revalidatePath('/firma')
  })
}
