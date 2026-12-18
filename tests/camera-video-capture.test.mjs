import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('camera recorder supports front/back capture and retry/use flow',()=>{
  const camera=read('components/CameraVideoRecorder.tsx')
  assert.match(camera,/getUserMedia/)
  assert.match(camera,/MediaRecorder/)
  assert.match(camera,/Videoyu Şimdi Çek/)
  assert.match(camera,/Kamerayı Değiştir/)
  assert.match(camera,/Videoyu Kullan/)
  assert.match(camera,/Tekrar Çek/)
})

test('Work video picker offers direct capture and file upload',()=>{
  const picker=read('components/WorkVideoPicker.tsx')
  assert.match(picker,/CameraVideoRecorder/)
  assert.match(picker,/initialFacing=\{application\?'user':'environment'\}/)
  assert.match(picker,/video\/webm/)
})

test('Akış and opportunity media picker also supports live camera capture',()=>{
  const picker=read('components/MediaPicker.tsx')
  assert.match(picker,/CameraVideoRecorder/)
  assert.match(picker,/bucket==='opportunity-media'\?'environment':'user'/)
})

test('camera-recorded WebM is allowed and validated',()=>{
  const media=read('lib/media.ts')
  const security=read('lib/security.ts')
  const migration=read('supabase/migrations/153_camera_webm_media_support.sql')
  assert.match(media,/video\/webm/)
  assert.match(media,/0x1a&&bytes\[1\]===0x45/)
  assert.match(security,/\['video\/mp4','video\/webm'\]/)
  assert.match(migration,/video\/webm/)
  assert.match(migration,/work-application-media/)
})
