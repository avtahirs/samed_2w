export const MEDIA_MAX_FILES=8
export const MEDIA_MAX_FILE_BYTES=25*1024*1024
export const MEDIA_MAX_TOTAL_BYTES=80*1024*1024
export const MEDIA_ALLOWED_MIME=['image/jpeg','image/png','image/webp','video/mp4','video/webm','application/pdf'] as const
export type MediaMime=typeof MEDIA_ALLOWED_MIME[number]
export type MediaKind='image'|'video'|'document'

export function sniffMediaMime(bytes:Uint8Array):MediaMime|null{
  const ascii=(start:number,end:number)=>String.fromCharCode(...bytes.slice(start,end))
  if(bytes[0]===0xff&&bytes[1]===0xd8&&bytes[2]===0xff)return 'image/jpeg'
  if(bytes[0]===0x89&&ascii(1,4)==='PNG'&&bytes[4]===13&&bytes[5]===10&&bytes[6]===26&&bytes[7]===10)return 'image/png'
  if(ascii(0,5)==='%PDF-')return 'application/pdf'
  if(ascii(0,4)==='RIFF'&&ascii(8,12)==='WEBP')return 'image/webp'
  if(ascii(4,8)==='ftyp')return 'video/mp4'
  if(bytes[0]===0x1a&&bytes[1]===0x45&&bytes[2]===0xdf&&bytes[3]===0xa3)return 'video/webm'
  return null
}

export function mediaKindForMime(mime:string):MediaKind|null{
  if(mime==='image/jpeg'||mime==='image/png'||mime==='image/webp')return 'image'
  if(mime==='video/mp4'||mime==='video/webm')return 'video'
  if(mime==='application/pdf')return 'document'
  return null
}

export function safeMediaFilename(name:string){
  const safe=name.replace(/[^a-zA-Z0-9._-]/g,'_').replace(/^[._-]+/,'').slice(-140)
  return safe||'media'
}

export function assertMediaEnvelope(files:File[],maxFiles=MEDIA_MAX_FILES,maxTotalBytes=MEDIA_MAX_TOTAL_BYTES){
  if(files.length>maxFiles)throw new Error(`En fazla ${maxFiles} medya dosyası yüklenebilir.`)
  const total=files.reduce((sum,file)=>sum+file.size,0)
  if(total>maxTotalBytes)throw new Error('Toplam medya boyutu 80 MB sınırını aşıyor.')
  for(const file of files){
    if(file.size>MEDIA_MAX_FILE_BYTES)throw new Error(`${file.name}: dosya başına 25 MB sınırı aşılıyor.`)
    if(!MEDIA_ALLOWED_MIME.includes(file.type as MediaMime))throw new Error(`${file.name}: desteklenmeyen dosya türü.`)
  }
}
