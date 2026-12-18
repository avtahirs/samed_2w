import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('Sourcing Project uses explicit project-level access matrix',()=>{
  const sql=read('supabase/migrations/057_sourcing_project_permission_matrix.sql')
  assert.match(sql,/create table if not exists public\.sourcing_project_access/)
  for(const field of ['can_view','can_edit','can_shortlist','can_decide','can_manage_access']){
    assert.match(sql,new RegExp(field))
  }
  assert.match(sql,/primary key\(project_id,user_id\)/)
  assert.match(sql,/foreign key\(company_id,user_id\) references public\.company_members/)
})

test('project creator owns full project permissions and company membership alone is not sufficient',()=>{
  const sql=read('supabase/migrations/057_sourcing_project_permission_matrix.sql')
  assert.match(sql,/pr\.created_by=p_user/)
  assert.match(sql,/ordinary company permissions do not/)
  assert.match(sql,/sourcing_project_access/)
  assert.match(sql,/project creator access is immutable/)
})

test('project permission gates protect view edit shortlist decision and access management',()=>{
  const sql=read('supabase/migrations/057_sourcing_project_permission_matrix.sql')
  assert.match(sql,/sourcing_project_user_has_permission\(id,auth\.uid\(\),'view'\)/)
  assert.match(sql,/project edit permission required/)
  assert.match(sql,/project shortlist permission required/)
  assert.match(sql,/project decision permission required/)
  assert.match(sql,/project access management permission required/)
})

test('shortlist selection and rejection require decision permission',()=>{
  const sql=read('supabase/migrations/057_sourcing_project_permission_matrix.sql')
  assert.match(sql,/p_stage in \('selected','rejected'\)/)
  assert.match(sql,/sourcing_project_user_has_permission\(s\.project_id,auth\.uid\(\),'decision'\)/)
})

test('sourcing creation is attached to company role matrix without widening project access',()=>{
  const sql=read('supabase/migrations/057_sourcing_project_permission_matrix.sql')
  assert.match(sql,/trade\.sourcing_create/)
  assert.match(sql,/\('manager','trade\.sourcing_create'\)/)
  assert.match(sql,/\('procurement','trade\.sourcing_create'\)/)
  assert.match(sql,/current_company_has_permission\('trade\.sourcing_create'\)/)
})

test('Tedarik UI shows and enforces project-specific controls',()=>{
  const detail=read('app/firsatlar/tedarik/[id]/page.tsx')
  const home=read('app/firsatlar/tedarik/page.tsx')
  const action=read('app/actions/core.ts')
  assert.match(detail,/sourcing_project_my_permissions/)
  assert.match(detail,/sourcing_project_team_access/)
  assert.match(detail,/PROJE BAZLI YETKİ/)
  assert.match(detail,/can_manage_access/)
  assert.match(detail,/can_shortlist/)
  assert.match(detail,/can_decide/)
  assert.match(home,/my_sourcing_projects/)
  assert.match(action,/set_sourcing_project_member_access/)
  assert.match(action,/update_sourcing_project/)
})
