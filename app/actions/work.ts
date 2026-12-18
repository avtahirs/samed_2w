'use server'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { z } from 'zod'
import { runAction, type ActionResult } from '@/lib/action-errors'
import { enforceUserTextModeration } from '@/lib/moderation'
import { requireRole, requireUser } from '@/lib/auth'
import { validatedStoredVideoPath } from '@/lib/security'

function csv(value:FormDataEntryValue|null){
  return String(value||'').split(',').map(x=>x.trim()).filter(Boolean).slice(0,25)
}

function criticalOperationKey(formData:FormData){
  const raw=String(formData.get('operation_key')||'').trim()
  return raw.length>=16&&raw.length<=120?raw:crypto.randomUUID()
}

export async function saveProfessionalProfile(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(profile.role==='admin') throw new Error('Platform yönetim hesabı profesyonel profil kullanamaz.')
    const headline=z.string().min(2).max(160).parse(formData.get('headline'))
    const city=z.string().max(100).parse(formData.get('city')||'')
    const country=z.string().min(2).max(100).parse(formData.get('country')||'TÜRKİYE')
    const summary=z.string().max(4000).parse(formData.get('summary')||'')
    await enforceUserTextModeration(supabase,'work.profile',[headline,summary])
    const skills=csv(formData.get('skills'))
    const expRaw=String(formData.get('experience_years')||'').trim()
    const experience=expRaw?z.coerce.number().int().min(0).max(70).parse(expRaw):null
    const portfolio=z.string().max(500).parse(formData.get('portfolio_url')||'')
    const linkedin=z.string().max(500).parse(formData.get('linkedin_url')||'')
    const phone=z.string().max(40).parse(formData.get('phone')||'')
    const {error}=await supabase.rpc('upsert_professional_profile',{
      p_headline:headline,p_city:city||null,p_country:country,p_summary:summary||null,p_skills:skills,
      p_experience_years:experience,p_open_to_work:formData.get('open_to_work')==='on',
      p_remote_ok:formData.get('remote_ok')==='on',p_portfolio_url:portfolio||null,
      p_linkedin_url:linkedin||null,p_phone:phone||null
    })
    if(error) throw error
    revalidatePath('/work')
    revalidatePath('/work/profile')
    revalidatePath('/work/profile/edit')
    redirect('/work/profile')
  })
}

export async function createWorkJob(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,user}=await requireRole('customer','provider')
    const title=z.string().min(3).max(180).parse(formData.get('title'))
    const category=z.string().min(2).max(120).parse(formData.get('category'))
    const employment=z.enum(['full_time','part_time','contract','internship','freelance']).parse(formData.get('employment_type'))
    const workplace=z.enum(['onsite','hybrid','remote']).parse(formData.get('workplace_type'))
    const city=z.string().max(100).parse(formData.get('city')||'')
    const country=z.string().min(2).max(100).parse(formData.get('country')||'TÜRKİYE')
    const description=z.string().min(20).max(10000).parse(formData.get('description'))
    const requirements=z.string().max(8000).parse(formData.get('requirements')||'')
    await enforceUserTextModeration(supabase,'work.job',[title,description,requirements])
    const deadline=String(formData.get('application_deadline')||'').trim()||null
    const requiredSkills=csv(formData.get('required_skills')).slice(0,20)
    const minExpRaw=String(formData.get('minimum_experience_years')||'').trim()
    const minimumExperience=minExpRaw?z.coerce.number().int().min(0).max(70).parse(minExpRaw):null
    const introVideo=await validatedStoredVideoPath(String(formData.get('intro_video_path')||''),user.id,supabase,'work-job-media')
    const {data:id,error}=await supabase.rpc('create_job_posting_v3',{
      p_title:title,p_category:category,p_employment_type:employment,p_workplace_type:workplace,
      p_city:city||null,p_country:country,p_description:description,p_requirements:requirements||null,
      p_application_deadline:deadline,p_required_skills:requiredSkills,
      p_minimum_experience_years:minimumExperience,p_intro_video_path:introVideo
    })
    if(error) throw error
    redirect('/work/jobs/'+id)
  })
}

export async function applyToWorkJob(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile,user}=await requireUser()
    if(profile.role==='admin') throw new Error('Platform yönetim hesabı iş başvurusu yapamaz.')
    const job=z.string().uuid().parse(formData.get('job_id'))
    const note=z.string().max(4000).parse(formData.get('cover_note')||'')
    await enforceUserTextModeration(supabase,'work.application',[note])
    const introVideo=await validatedStoredVideoPath(String(formData.get('intro_video_path')||''),user.id,supabase,'work-application-media')
    const {data:result,error}=await supabase.rpc('execute_work_application_with_video',{
      p_operation_key:criticalOperationKey(formData),
      p_job:job,
      p_cover_note:note||null,
      p_intro_video_path:introVideo
    })
    if(error) throw error
    const applicationId=(result as any)?.application_id||null
    await supabase.rpc('record_attributed_ad_conversion',{
      p_event_type:'application',p_subject_type:'job_posting',p_subject_id:job,p_reference_id:String(applicationId||job)
    })
    revalidatePath('/work/jobs/'+job)
    revalidatePath('/work/applications')
  })
}

export async function withdrawWorkApplication(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase,profile}=await requireUser()
    if(profile.role==='admin') throw new Error('Platform yönetim hesabı iş başvurusu yapamaz.')
    const application=z.string().uuid().parse(formData.get('application_id'))
    const job=z.string().uuid().parse(formData.get('job_id'))
    const {error}=await supabase.rpc('withdraw_job_application',{p_application:application})
    if(error) throw error
    revalidatePath('/work/jobs/'+job)
    revalidatePath('/work/applications')
  })
}

export async function changeWorkApplicationStatus(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer','provider','admin')
    const application=z.string().uuid().parse(formData.get('application_id'))
    const job=z.string().uuid().parse(formData.get('job_id'))
    const status=z.enum(['reviewing','shortlisted','accepted','rejected']).parse(formData.get('status'))
    const {error}=await supabase.rpc('execute_critical_operation',{
      p_operation_type:'work.application_status',
      p_operation_key:criticalOperationKey(formData),
      p_payload:{application_id:application,status}
    })
    if(error) throw error
    if(status==='accepted')await supabase.rpc('record_job_application_ad_accept',{p_application:application})
    revalidatePath('/work/jobs/'+job)
  })
}

export async function changeWorkJobStatus(previous:ActionResult|FormData, supplied?:FormData){
  const formData=supplied??previous as FormData
  return runAction(async()=>{
    const {supabase}=await requireRole('customer','provider','admin')
    const job=z.string().uuid().parse(formData.get('job_id'))
    const status=z.enum(['published','closed','filled','withdrawn']).parse(formData.get('status'))
    const {error}=await supabase.rpc('set_job_posting_status',{p_job:job,p_status:status})
    if(error) throw error
    revalidatePath('/work')
    revalidatePath('/work/jobs/'+job)
  })
}
