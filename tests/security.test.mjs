import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {authDestination,validatedUpload,validatedStoredFile,appOrigin} from '../lib/security.ts'
import {MEDIA_ALLOWED_MIME,MEDIA_MAX_FILE_BYTES,MEDIA_MAX_TOTAL_BYTES,assertMediaEnvelope,mediaKindForMime,safeMediaFilename,sniffMediaMime} from '../lib/media.ts'
import {runAction} from '../lib/action-errors.ts'
import {totp} from './helpers/totp.mjs'
import {z} from 'zod'
await test('callback destinations reject protocol-relative, backslash, encoded and external paths',()=>{
  for(const s of ['//evil.test','/\\evil.test','https://evil.test','/%2f%2fevil.test','/admin/users',null])assert.equal(authDestination(s),'/dashboard')
  assert.equal(authDestination('/auth/update-password'),'/auth/update-password')
  assert.equal(authDestination('/admin'),'/admin')
  assert.equal(authDestination('/dashboard'),'/dashboard')
})
await test('origin rejects credentials and production HTTP remote origin',()=>{
  const old=process.env.NEXT_PUBLIC_APP_URL,mode=process.env.NODE_ENV
  process.env.NEXT_PUBLIC_APP_URL='http://user:pass@evil.test';assert.throws(appOrigin)
  process.env.NODE_ENV='production';process.env.NEXT_PUBLIC_APP_URL='http://remote.test';assert.throws(appOrigin)
  process.env.NEXT_PUBLIC_APP_URL='https://weondu-servis.example/path';assert.equal(appOrigin(),'https://weondu-servis.example')
  if(old===undefined)delete process.env.NEXT_PUBLIC_APP_URL;else process.env.NEXT_PUBLIC_APP_URL=old
  if(mode===undefined)delete process.env.NODE_ENV;else process.env.NODE_ENV=mode
})
await test('upload checks size, file identity and signatures instead of trusting MIME/name',async()=>{
  const good=new File(['%PDF-1.7\nfixture'],'proof.pdf',{type:'application/pdf'})
  assert.equal(await validatedUpload(good,100,true),good)
  await assert.rejects(validatedUpload(new File(['<script>bad()</script>'],'proof.pdf',{type:'application/pdf'}),100,true))
  await assert.rejects(validatedUpload(new File(['%PDF-1.7\n'],'proof.png',{type:'image/png'}),100))
  await assert.rejects(validatedUpload(good,3))
  await assert.rejects(validatedUpload('string',100))
})
await test('supported media signatures accept JPEG PNG WEBP MP4 and reject provider-incompatible media',async()=>{
  const jpeg=new File([new Uint8Array([0xff,0xd8,0xff,0x00])],'photo.jpg',{type:'image/jpeg'})
  const png=new File([new Uint8Array([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a])],'image.png',{type:'image/png'})
  const webp=new File([new Uint8Array([0x52,0x49,0x46,0x46,0,0,0,0,0x57,0x45,0x42,0x50])],'image.webp',{type:'image/webp'})
  const mp4=new File([new Uint8Array([0,0,0,0,0x66,0x74,0x79,0x70,0,0,0,0])],'video.mp4',{type:'video/mp4'})
  assert.equal(await validatedUpload(jpeg,100),jpeg)
  assert.equal(await validatedUpload(png,100),png)
  assert.equal(await validatedUpload(webp,100),webp)
  assert.equal(await validatedUpload(mp4,100),mp4)
  await assert.rejects(validatedUpload(webp,100,true))
  await assert.rejects(validatedUpload(mp4,100,true))
})

await test('media publishing accepts 1-8 supported files and rejects count/size/type violations',()=>{
  const supported=[
    ['image/jpeg',new Uint8Array([0xff,0xd8,0xff,0])],
    ['image/png',new Uint8Array([0x89,0x50,0x4e,0x47,13,10,26,10])],
    ['image/webp',new Uint8Array([0x52,0x49,0x46,0x46,0,0,0,0,0x57,0x45,0x42,0x50])],
    ['video/mp4',new Uint8Array([0,0,0,0,0x66,0x74,0x79,0x70])],
    ['video/webm',new Uint8Array([0x1a,0x45,0xdf,0xa3])],
    ['application/pdf',new TextEncoder().encode('%PDF-')]
  ]
  assert.deepEqual(MEDIA_ALLOWED_MIME,[...supported.map(x=>x[0])])
  for(const [mime,bytes] of supported){
    assert.equal(sniffMediaMime(bytes),mime)
    assert.ok(mediaKindForMime(mime))
  }
  const one=[{name:'one.pdf',type:'application/pdf',size:1024}]
  const eight=Array.from({length:8},(_,i)=>({name:'file-'+i+'.jpg',type:'image/jpeg',size:1024}))
  assert.doesNotThrow(()=>assertMediaEnvelope(one))
  assert.doesNotThrow(()=>assertMediaEnvelope(eight))
  assert.throws(()=>assertMediaEnvelope([...eight,{name:'ninth.jpg',type:'image/jpeg',size:1}]),/En fazla 8/)
  assert.throws(()=>assertMediaEnvelope([{name:'huge.mp4',type:'video/mp4',size:MEDIA_MAX_FILE_BYTES+1}]),/25 MB/)
  assert.throws(()=>assertMediaEnvelope([
    {name:'a.mp4',type:'video/mp4',size:MEDIA_MAX_FILE_BYTES},
    {name:'b.mp4',type:'video/mp4',size:MEDIA_MAX_FILE_BYTES},
    {name:'c.mp4',type:'video/mp4',size:MEDIA_MAX_FILE_BYTES},
    {name:'d.mp4',type:'video/mp4',size:MEDIA_MAX_TOTAL_BYTES-3*MEDIA_MAX_FILE_BYTES+1}
  ]),/80 MB/)
  assert.throws(()=>assertMediaEnvelope([{name:'bad.exe',type:'application/octet-stream',size:100}]),/desteklenmeyen/)
  assert.equal(safeMediaFilename('../../sunum 01.mp4'),'sunum_01.mp4')
})

await test('private direct-upload references are prefix size and signature validated',async()=>{
  const form=new FormData()
  form.set('storage_path','11111111-1111-1111-1111-111111111111/file.mp4')
  const storage={
    storage:{from:()=>({createSignedUrl:async()=>({data:{signedUrl:'https://storage.test/file'},error:null})})}
  }
  const originalFetch=globalThis.fetch
  try{
    globalThis.fetch=async(_url,init)=>{
      if(init?.method==='HEAD')return new Response(null,{status:200,headers:{'content-type':'video/mp4','content-length':'1024'}})
      return new Response(new Uint8Array([0,0,0,0,0x66,0x74,0x79,0x70,0,0,0,0]),{
        status:206,headers:{'content-type':'video/mp4','content-range':'bytes 0-15/1024'}
      })
    }
    const stored=await validatedStoredFile(
      form,storage,'request-media','11111111-1111-1111-1111-111111111111/',15*1024*1024,
      ['image/jpeg','image/png','image/webp','application/pdf','video/mp4']
    )
    assert.equal(stored.mimeType,'video/mp4')
    assert.equal(stored.fileSize,1024)
    assert.equal(stored.mediaType,'video')
    const bad=new FormData();bad.set('storage_path','22222222-2222-2222-2222-222222222222/file.mp4')
    await assert.rejects(validatedStoredFile(
      bad,storage,'request-media','11111111-1111-1111-1111-111111111111/',15*1024*1024,
      ['video/mp4']
    ),/yolu geçersiz/)
  }finally{
    globalThis.fetch=originalFetch
  }
})

await test('server actions stay free of binary file payloads',()=>{
  const core=readFileSync(new URL('../app/actions/core.ts',import.meta.url),'utf8')
  const room=readFileSync(new URL('../app/actions/transaction-room.ts',import.meta.url),'utf8')
  const content=readFileSync(new URL('../app/actions/content.ts',import.meta.url),'utf8')
  for(const source of [core,room,content]){
    assert.doesNotMatch(source,/formData\.get\(['"]file['"]\)/)
    assert.doesNotMatch(source,/validatedUpload\(/)
  }
  const config=readFileSync(new URL('../next.config.ts',import.meta.url),'utf8')
  assert.match(config,/bodySizeLimit:'2mb'/)
})

await test('pending and upload loading feedback remain user-visible',()=>{
  const actionForm=readFileSync(new URL('../components/ActionForm.tsx',import.meta.url),'utf8')
  const mediaPicker=readFileSync(new URL('../components/MediaPicker.tsx',import.meta.url),'utf8')
  const directFile=readFileSync(new URL('../components/DirectFileField.tsx',import.meta.url),'utf8')
  assert.match(actionForm,/aria-busy=\{pending\}/)
  assert.match(actionForm,/Kaydediliyor/)
  assert.match(mediaPicker,/yükleme sürüyor/)
  assert.match(mediaPicker,/Medya yüklemesi tamamlanmadan yayınlayamazsınız/)
  assert.match(directFile,/Dosya güvenli depolamaya yükleniyor/)
  assert.match(directFile,/Dosya yüklemesi tamamlanmadan devam edemezsiniz/)
})

await test('server action validation is user-visible; Next redirects are rethrown',async()=>{
  assert.match((await runAction(async()=>{z.string().min(3).parse('x')})).error,/Alanları/)
  const e=Object.assign(new Error('redirect'),{digest:'NEXT_REDIRECT;replace;/dashboard;303;'})
  await assert.rejects(runAction(async()=>{throw e}),x=>x===e)
  assert.deepEqual(await runAction(async()=>{}),{success:true})
})

await test('TOTP staging helper matches RFC 6238 reference code',()=>{assert.equal(totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',59),'287082')})
