import {spawn} from 'node:child_process'
import assert from 'node:assert/strict'
import {writeFile} from 'node:fs/promises'
const port=3217, origin=`http://127.0.0.1:${port}`, configuredOrigin=process.env.NEXT_PUBLIC_APP_URL||origin
const child=spawn(process.execPath,['node_modules/next/dist/bin/next','start','--hostname','127.0.0.1','--port',String(port)],{
 env:{...process.env,NEXT_TELEMETRY_DISABLED:'1',NEXT_PUBLIC_APP_URL:origin,NEXT_PUBLIC_SUPABASE_URL:'http://127.0.0.1:59999',NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY:'local-smoke-placeholder',FEATURE_AI_OCR:'false'},stdio:['ignore','pipe','pipe']
})
let output='';child.stdout.on('data',x=>output+=x);child.stderr.on('data',x=>output+=x)
const results=[]
try {
  let ready=false
  for(let i=0;i<100;i++) {try {await fetch(`${origin}/api/health`);ready=true;break}catch{await new Promise(r=>setTimeout(r,100))}}
  assert.ok(ready,'Production server failed to start')
  for(const route of ['/','/kesfet','/work','/akis','/ucretlendirme','/api/health','/auth/login','/auth/signup','/auth/forgot-password','/legal/privacy','/legal/terms','/legal/warranty','/manifest.webmanifest','/register-sw.js','/sw.js']) {
    const r=await fetch(origin+route);assert.equal(r.status,200,route)
    assert.equal(r.headers.get('x-content-type-options'),'nosniff');results.push({route,status:r.status})
    if(route==='/api/health'){const json=await r.json();assert.equal(json.ok,true);assert.equal(json.version,'1.5.0')}
  }
  for(const route of ['/dashboard','/onboarding','/admin/users','/work/profile','/work/applications','/work/jobs/new','/akis/yeni','/gonderilerim','/kaydedilenler','/auth/update-password']) {
    const r=await fetch(origin+route,{redirect:'manual'});assert.equal(r.status,307,route);assert.ok(r.headers.get('location').includes('/auth/login'));results.push({route,status:r.status,location:r.headers.get('location')})
  }
  {const r=await fetch(origin+'/auth/mfa',{redirect:'manual'});assert.equal(r.status,404);results.push({route:'/auth/mfa retired route',status:r.status})}
  for(const destination of ['//evil.test','/\\evil.test','https://evil.test']) {
    const r=await fetch(`${origin}/auth/callback?next=${encodeURIComponent(destination)}`,{redirect:'manual'});assert.equal(r.status,307)
    assert.equal(new URL(r.headers.get('location'),origin).origin,new URL(configuredOrigin).origin);results.push({route:'callback '+destination,status:r.status})
  }
  const signupHtml=await (await fetch(origin+'/auth/signup')).text()
  const decode=s=>s.replace(/&quot;/g,'"').replace(/&#x27;/g,"'").replace(/&amp;/g,'&').replace(/&lt;/g,'<').replace(/&gt;/g,'>')
  const form=new FormData()
  for(const input of signupHtml.match(/<input[^>]*>/g)||[]){
    const name=input.match(/name="([^"]*)"/)?.[1],value=input.match(/value="([^"]*)"/)?.[1]
    if(name?.startsWith('$ACTION'))form.append(decode(name),decode(value||''))
  }
  assert.ok([...form.keys()].some(k=>k.startsWith('$ACTION')),'Server action metadata missing')
  assert.ok(signupHtml.includes('name="email"'),'Signup email field missing')
  results.push({route:'WEONDU unified account signup form',status:200})
  form.set('full_name','Audit User');form.set('email','audit-user@example.test');form.set('password','Audit-Only-12345');form.set('terms','on')
  form.set('audit_upload',new File([new Uint8Array(2*1024*1024)],'body-limit-fixture.bin'))
  const largeAction=await fetch(origin+'/auth/signup',{method:'POST',headers:{Origin:origin},body:form,redirect:'manual'})
  assert.ok(largeAction.status>=400,'Oversized multipart Server Action payload must be rejected; binary uploads use direct Storage')
  results.push({route:'REAL server action rejects oversized multipart; binary uploads use direct Storage',status:largeAction.status})
  form.delete('audit_upload');form.set('email','invalid-email')
  const invalid=await fetch(origin+'/auth/signup',{method:'POST',headers:{Origin:origin},body:form})
  assert.equal(invalid.status,200)
  assert.ok((await invalid.text()).includes('Alanları kontrol edin'))
  results.push({route:'REAL server action validation returns visible form error',status:invalid.status})
  const ai=await fetch(`${origin}/api/ai/device-scan`,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});assert.equal(ai.status,404);results.push({route:'removed legacy device scan endpoint',status:ai.status})
  await writeFile('docs/evidence/http-smoke.json',JSON.stringify({runtime:'Next.js production server; anonymous HTTP requests; dummy local Supabase URL, no real GoTrue session',results},null,2)+'\n')
  console.log(`${results.length} HTTP checks passed`)
} finally {child.kill('SIGTERM');await writeFile('docs/evidence/http-server.txt',output)}
