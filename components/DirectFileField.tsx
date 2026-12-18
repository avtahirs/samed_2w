'use client'
import {useEffect,useRef,useState} from 'react'
import {createClient} from '@/lib/supabase/client'
import {mediaKindForMime,safeMediaFilename,sniffMediaMime} from '@/lib/media'

type Props={
  bucket:'request-media'|'provider-docs'|'transfer-media'|'transaction-room-docs'|'profile-documents'
  prefix:string
  folderField?:string
  suffix?:string
  maxBytes:number
  allowedMime:readonly string[]
  label?:string
  required?:boolean
}

export default function DirectFileField({
  bucket,prefix,folderField,suffix,maxBytes,allowedMime,label='Dosya',required=true
}:Props){
  const rootRef=useRef<HTMLDivElement|null>(null)
  const generation=useRef(0)
  const [path,setPath]=useState('')
  const [fileName,setFileName]=useState('')
  const [mediaType,setMediaType]=useState('')
  const [mimeType,setMimeType]=useState('')
  const [status,setStatus]=useState<'idle'|'uploading'|'ready'|'error'>('idle')
  const [error,setError]=useState('')

  function form(){return rootRef.current?.closest('form') as HTMLFormElement|null}

  useEffect(()=>{
    const parent=form()
    if(!parent)return
    const block=(event:SubmitEvent)=>{
      if(status==='uploading'){
        event.preventDefault()
        setError('Dosya yüklemesi tamamlanmadan devam edemezsiniz.')
      }else if(required&&!path){
        event.preventDefault()
        setError('Dosya yüklemeden devam edemezsiniz.')
      }
    }
    parent.addEventListener('submit',block,true)
    return()=>parent.removeEventListener('submit',block,true)
  },[status,path,required])

  useEffect(()=>{
    if(!folderField)return
    const parent=form()
    const field=parent?.elements.namedItem(folderField) as HTMLInputElement|HTMLSelectElement|null
    if(!field)return
    const changed=()=>{
      if(!path)return
      generation.current++
      const old=path
      setPath('')
      setMediaType('')
      setMimeType('')
      setFileName('')
      setStatus('idle')
      setError('Dosya görünürlüğü/klasörü değişti. Dosyayı yeniden seçin.')
      void remove(old)
    }
    field.addEventListener('change',changed)
    return()=>field.removeEventListener('change',changed)
  },[folderField,path])

  async function remove(current:string){
    if(!current)return
    try{await createClient().storage.from(bucket).remove([current])}catch{}
  }

  function pathPrefix(){
    const parts=[prefix]
    if(folderField){
      const field=form()?.elements.namedItem(folderField) as HTMLInputElement|HTMLSelectElement|null
      const value=String(field?.value||'').trim()
      if(!/^[a-zA-Z0-9_-]+$/.test(value))throw new Error('Dosya klasörü belirlenemedi.')
      parts.push(value)
    }
    if(suffix)parts.push(suffix)
    return parts.filter(Boolean).join('/')
  }

  async function choose(event:React.ChangeEvent<HTMLInputElement>){
    const file=event.target.files?.[0]
    event.target.value=''
    if(!file)return
    const mine=++generation.current
    setError('')
    if(file.size<=0||file.size>maxBytes){setStatus('error');setError('Dosya boyutu sınırı aşıldı.');return}
    if(!allowedMime.includes(file.type)){setStatus('error');setError('Bu dosya türü desteklenmiyor.');return}
    const signature=sniffMediaMime(new Uint8Array(await file.slice(0,16).arrayBuffer()))
    if(!signature||signature!==file.type||!allowedMime.includes(signature)){
      setStatus('error');setError('Dosya içeriği ile dosya türü eşleşmiyor.');return
    }

    const old=path
    if(old){setPath('');await remove(old)}
    const supabase=createClient()
    const {data:{user}}=await supabase.auth.getUser()
    if(!user){setStatus('error');setError('Dosya yüklemek için yeniden giriş yapın.');return}

    let next=''
    try{
      next=pathPrefix()+'/'+crypto.randomUUID()+'-'+safeMediaFilename(file.name)
      setStatus('uploading')
      setFileName(file.name)
      const {error:uploadError}=await supabase.storage.from(bucket).upload(next,file,{contentType:file.type,upsert:false,cacheControl:'3600'})
      if(uploadError)throw uploadError
      if(mine!==generation.current){await remove(next);return}
      const kind=mediaKindForMime(signature)
      if(!kind)throw new Error('Dosya türü desteklenmiyor.')
      setPath(next)
      setMediaType(kind)
      setMimeType(signature)
      setStatus('ready')
    }catch(err){
      if(next)await remove(next)
      if(mine===generation.current){
        setPath('')
        setMediaType('')
        setMimeType('')
        setStatus('error')
        setError(err instanceof Error?err.message:'Dosya yüklenemedi.')
      }
    }
  }

  function clear(){
    generation.current++
    const old=path
    setPath('')
    setMediaType('')
    setMimeType('')
    setFileName('')
    setStatus('idle')
    setError('')
    void remove(old)
  }

  return <div className="direct-file-field" ref={rootRef}>
    <label>{label}
      <input type="file" accept={allowedMime.join(',')} onChange={choose} disabled={status==='uploading'}/>
    </label>
    {path&&<>
      <input type="hidden" name="storage_path" value={path}/>
      <input type="hidden" name="media_type" value={mediaType}/>
      <input type="hidden" name="original_filename" value={fileName}/>
      <input type="hidden" name="mime_type" value={mimeType}/>
    </>}
    {status==='uploading'&&<p role="status" className="muted">Dosya güvenli depolamaya yükleniyor…</p>}
    {status==='ready'&&<div className="okbox"><b>Hazır:</b> {fileName} <button type="button" className="btn ghost" onClick={clear}>Değiştir / Kaldır</button></div>}
    {error&&<p role="alert" className="error">{error}</p>}
  </div>
}
