import {MEDIA_MAX_FILE_BYTES,MEDIA_MAX_FILES,MEDIA_MAX_TOTAL_BYTES,assertMediaEnvelope,mediaKindForMime,sniffMediaMime,type MediaKind} from './media.ts'

export function authDestination(value: string | null): string {
  if(value==='/auth/update-password'||value==='/admin'||value==='/dashboard')return value
  return '/dashboard'
}

export function appOrigin(): string {
  const configured = process.env.NEXT_PUBLIC_APP_URL
  if (!configured) throw new Error('NEXT_PUBLIC_APP_URL tanımlanmalı')
  const url = new URL(configured)
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password) throw new Error('Geçersiz uygulama adresi')
  if (process.env.NODE_ENV === 'production' && url.protocol !== 'https:' && !['localhost','127.0.0.1'].includes(url.hostname)) throw new Error('Production adresi HTTPS olmalı')
  return url.origin
}

export async function validatedUpload(file: FormDataEntryValue | null, maxBytes: number, providerDoc = false): Promise<File> {
  if (!(file instanceof File) || !file.size) throw new Error('Dosya seçilmedi')
  if (file.size > maxBytes) throw new Error('Dosya boyutu sınırı aşıldı')
  const b = new Uint8Array(await file.slice(0,16).arrayBuffer())
  const type = sniffMediaMime(b)
  if (type !== file.type || (providerDoc && !['image/jpeg','image/png','application/pdf'].includes(type || ''))) throw new Error('Dosya içeriği/türü desteklenmiyor')
  return file
}


export function validatedMediaBatch(entries: FormDataEntryValue[], maxFiles = MEDIA_MAX_FILES, maxTotalBytes = MEDIA_MAX_TOTAL_BYTES): File[] {
  const files = entries.filter((entry): entry is File => entry instanceof File && entry.size > 0)
  assertMediaEnvelope(files,maxFiles,maxTotalBytes)
  return files
}

type PublicStorageClient={
  storage:{from:(bucket:string)=>{getPublicUrl:(path:string)=>{data:{publicUrl:string}}}}
}

export async function validatedStoredMedia(
  formData:FormData,
  userId:string,
  supabase:PublicStorageClient,
  bucket:'content-media'|'opportunity-media'
):Promise<{paths:string[],types:MediaKind[]}>{
  const paths=formData.getAll('media_paths').map(x=>String(x||'').trim()).filter(Boolean)
  const rawTypes=formData.getAll('media_types').map(x=>String(x||'').trim()).filter(Boolean)
  if(paths.length!==rawTypes.length||paths.length>MEDIA_MAX_FILES)throw new Error('Medya yükleme bilgisi geçersiz.')
  if(new Set(paths).size!==paths.length)throw new Error('Aynı medya dosyası birden fazla kez gönderilemez.')
  const types=rawTypes.map(type=>{
    if(type==='image'||type==='video'||type==='document')return type
    throw new Error('Medya türü geçersiz.')
  }) as MediaKind[]

  let totalBytes=0
  for(let i=0;i<paths.length;i++){
    const path=paths[i]
    if(!path.startsWith(userId+'/')||path.includes('..'))throw new Error('Medya yolu geçersiz.')
    const {data:{publicUrl}}=supabase.storage.from(bucket).getPublicUrl(path)
    const head=await fetch(publicUrl,{method:'HEAD',cache:'no-store'})
    if(!head.ok)throw new Error('Yüklenen medya doğrulanamadı.')
    const declaredMime=(head.headers.get('content-type')||'').split(';')[0].trim().toLowerCase()
    const declaredKind=mediaKindForMime(declaredMime)
    if(!declaredKind||declaredKind!==types[i])throw new Error('Yüklenen medya türü doğrulanamadı.')
    const headLength=Number(head.headers.get('content-length')||0)
    if(Number.isFinite(headLength)&&headLength>MEDIA_MAX_FILE_BYTES)throw new Error('Dosya boyutu sınırı aşıldı.')

    const partial=await fetch(publicUrl,{headers:{Range:'bytes=0-15'},cache:'no-store'})
    if(!partial.ok)throw new Error('Yüklenen medya içeriği doğrulanamadı.')
    const contentRange=partial.headers.get('content-range')||''
    const totalFromRange=Number(contentRange.split('/').pop()||0)
    const verifiedSize=Number.isFinite(totalFromRange)&&totalFromRange>0?totalFromRange:headLength
    if(!Number.isFinite(verifiedSize)||verifiedSize<=0)throw new Error('Yüklenen medya boyutu doğrulanamadı.')
    if(verifiedSize>MEDIA_MAX_FILE_BYTES)throw new Error('Dosya boyutu sınırı aşıldı.')
    totalBytes+=verifiedSize
    if(totalBytes>MEDIA_MAX_TOTAL_BYTES)throw new Error('Toplam medya boyutu 80 MB sınırını aşıyor.')

    const reader=partial.body?.getReader()
    const first=reader?await reader.read():null
    if(reader)await reader.cancel()
    const bytes=first?.value?first.value.slice(0,16):new Uint8Array()
    const sniffed=sniffMediaMime(bytes)
    if(!sniffed||sniffed!==declaredMime||mediaKindForMime(sniffed)!==types[i])throw new Error('Yüklenen medya içeriği/türü desteklenmiyor.')
  }

  return {paths,types}
}


type PrivateStorageClient={
  storage:{from:(bucket:string)=>{createSignedUrl:(path:string,expiresIn:number)=>Promise<{data:{signedUrl?:string}|null,error:unknown}>}}
}

export async function validatedStoredFile(
  formData:FormData,
  supabase:PrivateStorageClient,
  bucket:string,
  expectedPrefix:string,
  maxBytes:number,
  allowedMime:readonly string[]
):Promise<{path:string,mimeType:string,fileSize:number,mediaType:MediaKind}>{
  const path=String(formData.get('storage_path')||'').trim()
  if(!path||!path.startsWith(expectedPrefix)||path.includes('..')||path.includes('\\'))throw new Error('Yüklenen dosya yolu geçersiz.')
  const {data,error}=await supabase.storage.from(bucket).createSignedUrl(path,60)
  if(error||!data?.signedUrl)throw new Error('Yüklenen dosya doğrulanamadı.')

  const head=await fetch(data.signedUrl,{method:'HEAD',cache:'no-store'})
  if(!head.ok)throw new Error('Yüklenen dosya doğrulanamadı.')
  const declaredMime=(head.headers.get('content-type')||'').split(';')[0].trim().toLowerCase()
  if(!allowedMime.includes(declaredMime))throw new Error('Yüklenen dosya türü desteklenmiyor.')
  const headLength=Number(head.headers.get('content-length')||0)

  const partial=await fetch(data.signedUrl,{headers:{Range:'bytes=0-15'},cache:'no-store'})
  if(!partial.ok)throw new Error('Yüklenen dosya içeriği doğrulanamadı.')
  const contentRange=partial.headers.get('content-range')||''
  const totalFromRange=Number(contentRange.split('/').pop()||0)
  const fileSize=Number.isFinite(totalFromRange)&&totalFromRange>0?totalFromRange:headLength
  if(!Number.isFinite(fileSize)||fileSize<=0||fileSize>maxBytes)throw new Error('Dosya boyutu sınırı aşıldı.')

  const reader=partial.body?.getReader()
  const first=reader?await reader.read():null
  if(reader)await reader.cancel()
  const bytes=first?.value?first.value.slice(0,16):new Uint8Array()
  const sniffed=sniffMediaMime(bytes)
  if(!sniffed||sniffed!==declaredMime||!allowedMime.includes(sniffed))throw new Error('Yüklenen dosya içeriği/türü desteklenmiyor.')
  const mediaType=mediaKindForMime(sniffed)
  if(!mediaType)throw new Error('Yüklenen dosya türü desteklenmiyor.')
  return {path,mimeType:sniffed,fileSize,mediaType}
}


export async function validatedStoredVideoPath(
  pathValue:string,
  userId:string,
  supabase:PrivateStorageClient,
  bucket:'work-job-media'|'work-application-media',
  maxBytes=50*1024*1024
):Promise<string|null>{
  const path=String(pathValue||'').trim()
  if(!path)return null
  if(!path.startsWith(userId+'/')||path.includes('..')||path.includes('\\'))throw new Error('Yüklenen video yolu geçersiz.')

  const {data,error}=await supabase.storage.from(bucket).createSignedUrl(path,60)
  if(error||!data?.signedUrl)throw new Error('Yüklenen video doğrulanamadı.')

  const head=await fetch(data.signedUrl,{method:'HEAD',cache:'no-store'})
  if(!head.ok)throw new Error('Yüklenen video doğrulanamadı.')
  const declaredMime=(head.headers.get('content-type')||'').split(';')[0].trim().toLowerCase()
  if(!['video/mp4','video/webm'].includes(declaredMime))throw new Error('Yalnız MP4 veya güvenli kamera videosu desteklenir.')
  const headLength=Number(head.headers.get('content-length')||0)

  const partial=await fetch(data.signedUrl,{headers:{Range:'bytes=0-15'},cache:'no-store'})
  if(!partial.ok)throw new Error('Yüklenen video içeriği doğrulanamadı.')
  const contentRange=partial.headers.get('content-range')||''
  const totalFromRange=Number(contentRange.split('/').pop()||0)
  const fileSize=Number.isFinite(totalFromRange)&&totalFromRange>0?totalFromRange:headLength
  if(!Number.isFinite(fileSize)||fileSize<=0||fileSize>maxBytes)throw new Error('Video boyutu sınırı aşıldı.')

  const reader=partial.body?.getReader()
  const first=reader?await reader.read():null
  if(reader)await reader.cancel()
  const bytes=first?.value?first.value.slice(0,16):new Uint8Array()
  const sniffed=sniffMediaMime(bytes)
  if(!sniffed||!['video/mp4','video/webm'].includes(sniffed)||sniffed!==declaredMime)throw new Error('Video dosyasının gerçek içeriği doğrulanamadı.')
  return path
}
