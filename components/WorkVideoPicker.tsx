'use client'

import {useEffect,useRef,useState} from 'react'
import CameraVideoRecorder from '@/components/CameraVideoRecorder'
import {createClient} from '@/lib/supabase/client'
import {sniffMediaMime,safeMediaFilename} from '@/lib/media'

type Bucket='work-job-media'|'work-application-media'

export default function WorkVideoPicker({
  bucket,
  label,
  hint,
  maxBytes=50*1024*1024
}:{
  bucket:Bucket
  label:string
  hint:string
  maxBytes?:number
}){
  const [path,setPath]=useState('')
  const [preview,setPreview]=useState('')
  const [name,setName]=useState('')
  const [error,setError]=useState('')
  const [uploading,setUploading]=useState(false)
  const rootRef=useRef<HTMLDivElement|null>(null)
  const generation=useRef(0)

  useEffect(()=>{
    const form=rootRef.current?.closest('form') as HTMLFormElement|null
    if(!form)return
    const block=(event:SubmitEvent)=>{
      if(uploading){
        event.preventDefault()
        setError('Video yüklemesi tamamlanmadan devam edemezsiniz.')
      }
    }
    form.addEventListener('submit',block,true)
    return()=>form.removeEventListener('submit',block,true)
  },[uploading])

  async function removeUploaded(value:string){
    if(!value)return
    try{await createClient().storage.from(bucket).remove([value])}catch{}
  }

  async function uploadFile(file:File){
    const current=++generation.current
    setError('')

    if(!['video/mp4','video/webm'].includes(file.type)){
      setError('Yalnız MP4 veya WEONDU kamera kaydı yüklenebilir.')
      return
    }
    if(file.size>maxBytes){
      setError('Video boyutu 50 MB sınırını aşıyor.')
      return
    }

    const header=new Uint8Array(await file.slice(0,16).arrayBuffer())
    const sniffed=sniffMediaMime(header)
    if(!sniffed||sniffed!==file.type||!['video/mp4','video/webm'].includes(sniffed)){
      setError('Video dosyasının gerçek içeriği doğrulanamadı.')
      return
    }

    setUploading(true)
    const supabase=createClient()
    const {data:{user}}=await supabase.auth.getUser()
    if(!user){setUploading(false);setError('Video yüklemek için yeniden giriş yapın.');return}

    const oldPath=path
    const newPath=user.id+'/draft-'+crypto.randomUUID()+'/'+crypto.randomUUID()+'-'+safeMediaFilename(file.name)
    const {error:uploadError}=await supabase.storage.from(bucket).upload(newPath,file,{
      contentType:file.type,upsert:false,cacheControl:'3600'
    })
    if(current!==generation.current){
      await removeUploaded(newPath)
      return
    }
    if(uploadError){
      setUploading(false)
      setError(uploadError.message||'Video yüklenemedi.')
      return
    }

    if(oldPath)await removeUploaded(oldPath)
    if(preview)URL.revokeObjectURL(preview)
    setPath(newPath)
    setPreview(URL.createObjectURL(file))
    setName(file.name)
    setUploading(false)
  }

  async function change(e:React.ChangeEvent<HTMLInputElement>){
    const file=e.target.files?.[0]
    e.target.value=''
    if(file)await uploadFile(file)
  }

  function clear(){
    generation.current++
    const old=path
    setPath('')
    setName('')
    if(preview)URL.revokeObjectURL(preview)
    setPreview('')
    setError('')
    setUploading(false)
    void removeUploaded(old)
  }

  const application=bucket==='work-application-media'

  return <div className="media-picker" ref={rootRef}>
    <div className="media-section-label">{label} <span className="muted">(isteğe bağlı)</span></div>

    <CameraVideoRecorder
      onCaptured={uploadFile}
      initialFacing={application?'user':'environment'}
      maxSeconds={60}
      disabled={uploading}
    />

    <div className="media-choice-divider"><span>veya</span></div>

    <label className="media-drop">
      <input type="file" accept="video/mp4,video/webm" onChange={change}/>
      <span className="media-drop-icon">⇧</span>
      <b>Telefondan / bilgisayardan video seçin</b>
      <small>{hint} · MP4 veya WebM · en fazla 50 MB</small>
    </label>

    {path&&<input type="hidden" name="intro_video_path" value={path}/>}
    {preview&&<div className="media-preview-grid">
      <div className="media-preview">
        <video src={preview} controls playsInline preload="metadata"/>
        <span>Tanıtım videosu</span>
        <small>{name}</small>
      </div>
    </div>}
    {path&&<button className="btn ghost" type="button" onClick={clear} disabled={uploading}>Videoyu Kaldır</button>}
    {uploading&&<p className="muted">Video yükleniyor…</p>}
    {error&&<p role="alert" className="error">{error}</p>}
  </div>
}
