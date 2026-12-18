'use server'
import { revalidatePath } from 'next/cache'
import { z } from 'zod'
import { requireCompanyUser } from '@/lib/auth'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import { validatedStoredFile } from '@/lib/security'
import { runAction, type ActionResult } from '@/lib/action-errors'
import { enforceUserTextModeration } from '@/lib/moderation'

const stepSchema=z.enum(['documents_ready','delivery_or_work','completion_ready'])
const milestoneCode=z.string().regex(/^[a-z0-9_]{2,60}$/)

export async function addRoomNote(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const layer=z.enum(['shared','internal']).parse(formData.get('layer'))
    const entryType=z.enum(['note','decision','milestone']).parse(formData.get('entry_type'))
    const body=z.string().trim().min(1).max(6000).parse(formData.get('body'))
    if(layer==='shared')await enforceUserTextModeration(supabase,'operations.message',[body])
    const {error}=await supabase.rpc('add_transaction_room_note',{p_operation:operation,p_layer:layer,p_entry_type:entryType,p_body:body})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function confirmRoomStep(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const step=stepSchema.parse(formData.get('step_code'))
    const {error}=await supabase.rpc('confirm_transaction_room_step',{p_operation:operation,p_step:step})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function revokeRoomStep(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const step=stepSchema.parse(formData.get('step_code'))
    const {error}=await supabase.rpc('revoke_transaction_room_step',{p_operation:operation,p_step:step})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function uploadRoomDocument(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const layer=z.enum(['shared','internal']).parse(formData.get('layer'))
    const title=z.string().trim().min(1).max(180).parse(formData.get('title'))
    const {data:companyId,error:companyErr}=await supabase.rpc('current_company_id')
    if(companyErr||!companyId)throw companyErr||new Error('Firma bulunamadı')
    const prefix=operation+'/'+layer+'/'+companyId+'/'
    const stored=await validatedStoredFile(
      formData,supabase,'transaction-room-docs',prefix,20*1024*1024,
      ['application/pdf','image/jpeg','image/png','image/webp','video/mp4']
    )
    const {error}=await supabase.rpc('register_transaction_room_document',{
      p_operation:operation,p_layer:layer,p_title:title,p_storage_path:stored.path,p_mime_type:stored.mimeType,p_file_size:stored.fileSize
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}


export async function submitPerformanceCard(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const score=(name:string)=>z.coerce.number().int().min(1).max(5).parse(formData.get(name))
    const wouldWorkAgain=z.enum(['yes','no']).parse(formData.get('would_work_again'))==='yes'
    const comment=z.string().trim().max(3000).parse(formData.get('comment')||'')
    const {error}=await supabase.rpc('submit_transaction_performance',{
      p_operation:operation,
      p_quality:score('quality_score'),
      p_delivery:score('delivery_score'),
      p_communication:score('communication_score'),
      p_commercial:score('commercial_score'),
      p_would_work_again:wouldWorkAgain,
      p_comment:comment
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/kabiliyet')
  })
}


export async function declareExternalPaymentPaid(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const paidOn=z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(formData.get('paid_on'))
    const reference=z.string().trim().max(180).parse(formData.get('payment_reference')||'')
    const note=z.string().trim().max(2000).parse(formData.get('declaration_note')||'')
    const {error}=await supabase.rpc('declare_external_payment_paid',{
      p_operation:operation,p_paid_on:paidOn,p_reference:reference,p_note:note
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function confirmExternalPaymentReceived(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const note=z.string().trim().max(2000).parse(formData.get('confirmation_note')||'')
    const {error}=await supabase.rpc('confirm_external_payment_received',{p_operation:operation,p_note:note})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function disputeExternalPayment(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const note=z.string().trim().min(10).max(2000).parse(formData.get('dispute_note'))
    const {error}=await supabase.rpc('dispute_external_payment',{p_operation:operation,p_note:note})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function uploadExternalPaymentEvidence(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const title=z.string().trim().min(1).max(180).parse(formData.get('title'))
    const evidenceType=z.enum(['payment_receipt','bank_confirmation','invoice','other']).parse(formData.get('evidence_type'))
    const {data:companyId,error:companyErr}=await supabase.rpc('current_company_id')
    if(companyErr||!companyId)throw companyErr||new Error('Firma bulunamadı')
    const prefix=operation+'/shared/'+companyId+'/'
    const stored=await validatedStoredFile(
      formData,supabase,'transaction-room-docs',prefix,10*1024*1024,
      ['application/pdf','image/jpeg','image/png','image/webp']
    )
    const {error}=await supabase.rpc('register_external_payment_evidence_file',{
      p_operation:operation,p_title:title,p_storage_path:stored.path,
      p_mime_type:stored.mimeType,p_file_size:stored.fileSize,p_evidence_type:evidenceType
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function declareTransactionResult(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const resultCode=z.enum(['completed','partial','not_completed','cancelled_by_agreement']).parse(formData.get('result_code'))
    const resultDate=z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(formData.get('result_date'))
    const summary=z.string().trim().max(3000).parse(formData.get('summary')||'')
    const {error}=await supabase.rpc('declare_transaction_result',{
      p_operation:operation,p_result_code:resultCode,p_result_date:resultDate,p_summary:summary
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function uploadTransactionResultEvidence(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const title=z.string().trim().min(1).max(180).parse(formData.get('title'))
    const evidenceType=z.enum(['delivery_receipt','acceptance_certificate','inspection_report','completion_document','photo_video','other']).parse(formData.get('evidence_type'))
    const {data:companyId,error:companyErr}=await supabase.rpc('current_company_id')
    if(companyErr||!companyId)throw companyErr||new Error('Firma bulunamadı')
    const prefix=operation+'/shared/'+companyId+'/'
    const stored=await validatedStoredFile(
      formData,supabase,'transaction-room-docs',prefix,20*1024*1024,
      ['application/pdf','image/jpeg','image/png','image/webp','video/mp4']
    )
    const {error}=await supabase.rpc('register_transaction_result_evidence_file',{
      p_operation:operation,p_title:title,p_storage_path:stored.path,
      p_mime_type:stored.mimeType,p_file_size:stored.fileSize,p_evidence_type:evidenceType
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function openTransactionCase(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const caseType=z.enum(['quality','delivery','quantity','payment','technical','warranty','other']).parse(formData.get('case_type'))
    const requestedResolution=z.string().trim().min(2).max(1000).parse(formData.get('requested_resolution'))
    const description=z.string().trim().min(10).max(8000).parse(formData.get('description'))
    const {error}=await supabase.rpc('open_transaction_case',{
      p_operation:operation,p_case_type:caseType,p_requested_resolution:requestedResolution,p_description:description
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/admin/cases')
  })
}

export async function respondTransactionCase(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const caseId=z.string().uuid().parse(formData.get('case_id'))
    const body=z.string().trim().min(1).max(8000).parse(formData.get('body'))
    const {error}=await supabase.rpc('respond_transaction_case',{p_case:caseId,p_body:body})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/admin/cases')
  })
}

export async function adminResolveTransactionCase(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requirePlatformAdmin('approvals.manage')
    const caseId=z.string().uuid().parse(formData.get('case_id'))
    const status=z.enum(['under_review','resolved','closed']).parse(formData.get('status'))
    const resolution=z.string().trim().min(2).max(8000).parse(formData.get('resolution'))
    const {error}=await supabase.rpc('admin_resolve_transaction_case',{p_case:caseId,p_status:status,p_resolution:resolution})
    if(error)throw error
    revalidatePath('/admin/cases')
  })
}


export async function configureTransactionMilestone(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const code=milestoneCode.parse(formData.get('milestone_code'))
    const dueRaw=String(formData.get('due_at')||'').trim()
    const dueAt=dueRaw?new Date(dueRaw).toISOString():null
    const criteria=z.string().trim().max(3000).parse(formData.get('acceptance_criteria')||'')
    const documentRequired=formData.get('document_required')==='on'
    const isRequired=formData.get('is_required')==='on'
    const {error}=await supabase.rpc('configure_transaction_milestone',{
      p_operation:operation,p_code:code,p_due_at:dueAt,p_acceptance_criteria:criteria,
      p_document_required:documentRequired,p_is_required:isRequired
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function confirmTransactionMilestone(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const code=milestoneCode.parse(formData.get('milestone_code'))
    const {error}=await supabase.rpc('confirm_transaction_milestone',{p_operation:operation,p_code:code})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function revokeTransactionMilestone(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const code=milestoneCode.parse(formData.get('milestone_code'))
    const {error}=await supabase.rpc('revoke_transaction_milestone',{p_operation:operation,p_code:code})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}

export async function uploadMilestoneDocument(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const code=milestoneCode.parse(formData.get('milestone_code'))
    const title=z.string().trim().min(1).max(180).parse(formData.get('title'))
    const {data:companyId,error:companyErr}=await supabase.rpc('current_company_id')
    if(companyErr||!companyId)throw companyErr||new Error('Firma bulunamadı')
    const prefix=operation+'/shared/'+companyId+'/'
    const stored=await validatedStoredFile(
      formData,supabase,'transaction-room-docs',prefix,20*1024*1024,
      ['application/pdf','image/jpeg','image/png','image/webp','video/mp4']
    )
    const {error}=await supabase.rpc('register_transaction_room_document_v2',{
      p_operation:operation,p_layer:'shared',p_title:title,p_storage_path:stored.path,
      p_mime_type:stored.mimeType,p_file_size:stored.fileSize,p_milestone:code
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
  })
}


export async function createInternalApprovalChain(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const gate=z.string().regex(/^[a-z0-9_]{2,60}$/).parse(formData.get('gate_milestone_code'))
    const title=z.string().trim().min(2).max(180).parse(formData.get('title'))
    const note=z.string().trim().max(3000).parse(formData.get('note')||'')
    const uid=(name:string,required:boolean)=>{
      const raw=String(formData.get(name)||'').trim()
      return required?z.string().uuid().parse(raw):null
    }
    const requireManager=formData.get('require_manager')==='on'
    const requireBudget=formData.get('require_budget')==='on'
    const requireLegal=formData.get('require_legal')==='on'
    const requireFinal=formData.get('require_final')==='on'
    const {error}=await supabase.rpc('create_transaction_internal_approval_chain',{
      p_operation:operation,
      p_gate_milestone:gate,
      p_title:title,
      p_note:note,
      p_manager:uid('manager_user_id',requireManager),
      p_budget_owner:uid('budget_owner_user_id',requireBudget),
      p_legal_compliance:uid('legal_user_id',requireLegal),
      p_final_authority:uid('final_user_id',requireFinal),
      p_require_manager:requireManager,
      p_require_budget:requireBudget,
      p_require_legal:requireLegal,
      p_require_final:requireFinal
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/islemler/onay-bekleyenler')
  })
}

export async function decideInternalApprovalStep(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const chain=z.string().uuid().parse(formData.get('chain_id'))
    const decision=z.enum(['approve','reject']).parse(formData.get('decision'))
    const comment=z.string().trim().max(3000).parse(formData.get('comment')||'')
    if(decision==='reject'&&comment.length<5)throw new Error('Ret gerekçesi en az 5 karakter olmalıdır.')
    const {error}=await supabase.rpc('decide_transaction_internal_approval_step',{
      p_chain:chain,p_decision:decision,p_comment:comment
    })
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/islemler/onay-bekleyenler')
  })
}

export async function restartInternalApprovalChain(previous:ActionResult|FormData,supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireCompanyUser()
    const operation=z.string().uuid().parse(formData.get('operation_id'))
    const chain=z.string().uuid().parse(formData.get('chain_id'))
    const note=z.string().trim().max(3000).parse(formData.get('note')||'')
    const {error}=await supabase.rpc('restart_transaction_internal_approval_chain',{p_chain:chain,p_note:note})
    if(error)throw error
    revalidatePath('/islemler/'+operation)
    revalidatePath('/islemler/onay-bekleyenler')
  })
}
