import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('Work company permissions explicitly separate publish manage view review and decision',()=>{
  const sql=read('supabase/migrations/063_work_company_permission_model.sql')
  for(const permission of [
    'work.job_publish','work.job_manage','work.applicant_view',
    'work.application_review','work.application_decide'
  ]) assert.match(sql,new RegExp(permission.replace('.','\\.')))
  assert.match(sql,/hr_recruitment/)
})

test('Work job creation requires explicit publish authority',()=>{
  const sql=read('supabase/migrations/063_work_company_permission_model.sql')
  assert.match(sql,/current_company_has_permission\('work\.job_publish'\)/)
  assert.match(sql,/work\.job_publish permission required/)
})

test('Work applicant access is no longer granted by company membership alone',()=>{
  const sql=read('supabase/migrations/063_work_company_permission_model.sql')
  assert.match(sql,/current_company_has_permission\('work\.applicant_view'\)/)
  assert.doesNotMatch(sql,/public\.is_company_member\(j\.company_id\).*work_job_applicant_comparison/s)
  assert.match(sql,/work\.applicant_view permission required/)
})

test('review and final decision use different permissions',()=>{
  const sql=read('supabase/migrations/063_work_company_permission_model.sql')
  assert.match(sql,/when p_status in \('accepted','rejected'\) then 'work\.application_decide'/)
  assert.match(sql,/else 'work\.application_review'/)
})

test('Work application notifications only go to authorized applicant viewers',()=>{
  const sql=read('supabase/migrations/063_work_company_permission_model.sql')
  assert.match(sql,/company_user_has_permission\(j\.company_id,cm\.user_id,'work\.applicant_view'\)/)
})

test('Work UI hides employer actions unless the user has the required permission',()=>{
  const nav=read('components/WorkNav.tsx')
  const home=read('app/work/page.tsx')
  const newJob=read('app/work/jobs/new/page.tsx')
  const jobs=read('app/work/jobs/page.tsx')
  const detail=read('app/work/jobs/[id]/page.tsx')
  assert.match(nav,/permissions\?\.can_publish/)
  assert.match(home,/workPermissions\?\.can_publish/)
  assert.match(newJob,/permissions\?\.can_publish/)
  assert.match(jobs,/permissions\?\.can_manage_jobs/)
  assert.match(detail,/workPermissions\?\.can_view_applicants/)
  assert.match(detail,/workPermissions\?\.can_review_applications/)
  assert.match(detail,/workPermissions\?\.can_decide_applications/)
})

test('any signed-in non-admin user can use personal Work profile and application controls',()=>{
  const sql=read('supabase/migrations/093_unified_user_work_access.sql')
  const actions=read('app/actions/work.ts')
  const account=read('app/dashboard/page.tsx')
  const edit=read('app/work/profile/edit/page.tsx')
  const applications=read('app/work/applications/page.tsx')
  assert.match(sql,/role<>'admin'/)
  assert.match(actions,/requireUser\(\)/)
  assert.match(actions,/execute_work_application_with_video/)
  assert.match(read('supabase/migrations/111_critical_operation_executor_fix.sql'),/public\.submit_job_application/)
  assert.match(actions,/withdraw_job_application/)
  assert.match(account,/href="\/work\/profile\/edit"/)
  assert.match(account,/href="\/work\/applications"/)
  assert.match(edit,/await requireUser\(\)/)
  assert.match(edit,/if\(profile\.role==='admin'\)redirect\('\/admin'\)/)
  assert.match(applications,/await requireUser\(\)/)
  assert.match(applications,/if\(profile\.role==='admin'\)redirect\('\/admin'\)/)
})

test('one WEONDU account can add Business company context and still keep Work capability',()=>{
  const sql=read('supabase/migrations/094_unified_user_business_access.sql')
  const onboarding=read('app/onboarding/page.tsx')
  const work=read('supabase/migrations/093_unified_user_work_access.sql')
  assert.match(sql,/v_role='admin'/)
  assert.match(sql,/then 'customer'::public\.user_role/)
  assert.doesNotMatch(onboarding,/profile\.role==='professional'.*redirect\('\/work\/profile'\)/s)
  assert.match(work,/role<>'admin'/)
})

test('companyless user sees Business and Work choice from the unified account dashboard',()=>{
  const dashboard=read('app/dashboard/page.tsx')
  assert.match(dashboard,/\{!companies\.length&&<section className="account-company-empty">/)
  assert.match(dashboard,/href="\/onboarding">Şirket Oluştur \/ Daveti Tamamla/)
  assert.match(dashboard,/<b>WEONDU Work<\/b>/)
  assert.match(dashboard,/href="\/work"/)
})


test('Work-only users can be invited to and join a Business company with the same account',()=>{
  const invite=read('supabase/migrations/098_unified_account_company_invite_creation.sql')
  const accept=read('supabase/migrations/097_unified_account_company_invites.sql')
  assert.match(invite,/target_role<>'professional'/)
  assert.match(invite,/platform management account cannot join a company/)
  assert.match(accept,/if target_role='professional'/)
  assert.match(accept,/set role=case when company_is_provider then 'provider'/)
  assert.match(accept,/unified_account/)
})
