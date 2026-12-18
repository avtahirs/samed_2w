import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
const migration=read('supabase/migrations/152_work_video_media.sql')
const work=read('app/actions/work.ts')
const newJob=read('app/work/jobs/new/page.tsx')
const detail=read('app/work/jobs/[id]/page.tsx')
const picker=read('components/WorkVideoPicker.tsx')
const security=read('lib/security.ts')

test('Work job videos are public and application videos are private',()=>{
  assert.match(migration,/work-job-media','work-job-media',true/)
  assert.match(migration,/work-application-media','work-application-media',false/)
  assert.match(migration,/work_application_media_select/)
  assert.match(migration,/work\.applicant_view/)
})

test('Work videos accept validated MP4 or WebM with explicit size cap',()=>{
  assert.match(picker,/accept="video\/mp4,video\/webm"/)
  assert.match(picker,/50\*1024\*1024/)
  assert.match(picker,/\['video\/mp4','video\/webm'\]\.includes\(sniffed\)/)
  assert.match(security,/validatedStoredVideoPath/)
  assert.match(security,/\['video\/mp4','video\/webm'\]\.includes\(declaredMime\)/)
})

test('job creation and application actions persist optional videos',()=>{
  assert.match(work,/create_job_posting_v3/)
  assert.match(work,/execute_work_application_with_video/)
  assert.match(work,/work-job-media/)
  assert.match(work,/work-application-media/)
  assert.match(migration,/intro_video_path/)
})

test('Work UI exposes optional job and candidate videos',()=>{
  assert.match(newJob,/WorkVideoPicker/)
  assert.match(newJob,/Video zorunlu değildir/)
  assert.match(detail,/VİDEOLU İLAN/)
  assert.match(detail,/Kısa tanıtım videosu/)
  assert.match(detail,/Aday tanıtım videosu/)
  assert.match(detail,/createSignedUrl/)
})
