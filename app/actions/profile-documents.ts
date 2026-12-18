'use server'

import {revalidatePath} from 'next/cache'
import {z} from 'zod'
import {runAction,type ActionResult} from '@/lib/action-errors'
import {requireUser} from '@/lib/auth'

const ownerKindSchema=z.enum(['person','company'])
const documentTypeSchema=z.enum([
  'trade_registry','activity_certificate','signature_circular','tax_certificate','capacity_report',
  'company_license','company_certificate',
  'diploma','graduation','mastership','journeyman','vocational_qualification',
  'professional_license','course','participation','certificate','other'
])
const mimeSchema=z.enum(['application/pdf','image/jpeg','image/png','image/webp'])

function optionalDate(value:FormDataEntryValue|null){
  const s=String(value||'').trim()
  if(!s)return null
  return z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(s)
}

function revalidateOwner(ownerKind:'person'|'company',userId:string,companyId:string|null){
  if(ownerKind==='person'){
    revalidatePath('/dashboard')
    revalidatePath('/kullanici/'+userId)
  }else if(companyId){
    revalidatePath('/firma')
    revalidatePath('/sirket/'+companyId)
  }
}

export async function saveProfileDocument(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireUser()
    const ownerKind=ownerKindSchema.parse(formData.get('owner_kind'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const companyId=ownerKind==='company'?z.string().uuid().parse(companyRaw):null
    const documentType=documentTypeSchema.parse(formData.get('document_type'))
    const title=z.string().trim().min(2).max(180).parse(formData.get('title'))
    const issuer=z.string().trim().max(180).parse(formData.get('issuer')||'')
    const documentNumber=z.string().trim().max(100).parse(formData.get('document_number')||'')
    const storagePath=z.string().trim().min(10).max(500).parse(formData.get('storage_path'))
    const originalFilename=z.string().trim().max(240).parse(formData.get('original_filename')||'')
    const mimeType=mimeSchema.parse(formData.get('mime_type'))
    const issuedOn=optionalDate(formData.get('issued_on'))
    const expiresOn=optionalDate(formData.get('expires_on'))
    const showOnProfile=formData.get('show_on_profile')==='on'

    const {error}=await supabase.rpc('save_profile_document',{
      p_owner_kind:ownerKind,
      p_owner_company:companyId,
      p_document_type:documentType,
      p_title:title,
      p_issuer:issuer||null,
      p_document_number:documentNumber||null,
      p_issued_on:issuedOn,
      p_expires_on:expiresOn,
      p_storage_path:storagePath,
      p_original_filename:originalFilename||null,
      p_mime_type:mimeType,
      p_show_on_profile:showOnProfile
    })
    if(error)throw error
    revalidateOwner(ownerKind,user.id,companyId)
  })
}

export async function setProfileDocumentVisibility(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireUser()
    const document=z.string().uuid().parse(formData.get('document_id'))
    const ownerKind=ownerKindSchema.parse(formData.get('owner_kind'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const companyId=ownerKind==='company'?z.string().uuid().parse(companyRaw):null
    const show=formData.get('show_on_profile')==='on'
    const {error}=await supabase.rpc('set_profile_document_visibility',{p_document:document,p_show:show})
    if(error)throw error
    revalidateOwner(ownerKind,user.id,companyId)
  })
}

export async function deleteProfileDocument(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireUser()
    const document=z.string().uuid().parse(formData.get('document_id'))
    const ownerKind=ownerKindSchema.parse(formData.get('owner_kind'))
    const companyRaw=String(formData.get('company_id')||'').trim()
    const companyId=ownerKind==='company'?z.string().uuid().parse(companyRaw):null

    const {data:path,error}=await supabase.rpc('delete_profile_document_record',{p_document:document})
    if(error)throw error
    if(path){
      const {error:removeError}=await supabase.storage.from('profile-documents').remove([String(path)])
      if(removeError)throw removeError
    }
    revalidateOwner(ownerKind,user.id,companyId)
  })
}
