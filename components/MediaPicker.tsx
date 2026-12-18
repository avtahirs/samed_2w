'use client'
import {useEffect,useMemo,useRef,useState} from 'react'
import CameraVideoRecorder from '@/components/CameraVideoRecorder'
import {createClient} from '@/lib/supabase/client'
import {MEDIA_ALLOWED_MIME,MEDIA_MAX_FILE_BYTES,MEDIA_MAX_TOTAL_BYTES,assertMediaEnvelope,mediaKindForMime,safeMediaFilename,sniffMediaMime,type MediaKind} from '@/lib/media'

type Picked={
  file:File
  url:string
  path:string
  mediaType:MediaKind
  status:'uploading'|'ready'|'error'
  error?:string
}

export default function MediaPicker({maxFiles=8,bucket='content-media'}:{name?:string,maxFiles?:number,bucket?:'content-media'|'opportunity-media'}){
  const [picked,setPicked]=useState<Picked[]>([])
  const [error,setError]=useState('')
  const uploadGeneration=useRef(0)
  const rootRef=useRef<HTMLDivElement|null>(null)
  const total=useMemo(()=>picked.reduce((s,x)=>s+x.file.size,0),[picked])
  const uploading=picked.some(x=>x.status==='uploading')

  useEffect(()=>{
    const form=rootRef.current?.closest('form') as HTMLFormElement|null
    if(!form)return
    const block=(event:SubmitEvent)=>{
      if(uploading){
        event.preventDefault()
        setError('Medya yüklemesi tamamlanmadan yayınlayamazsınız.')
      }
    }
    form.addEventListener('submit',block,true)
    return()=>form.removeEventListener('submit',block,true)
  },[uploading])

  async function removeUploaded(paths:string[]){
    if(!paths.length)return
    try{await createClient().storage.from(bucket).remove(paths)}catch{}
  }

  async function change(e:React.ChangeEvent<HTMLInputElement>){
    const generation=++uploadGeneration.current
    setError('')
    const files=Array.from(e.target.files||[])
    e.target.value=''
    try{
      assertMediaEnvelope(files,maxFiles,MEDIA_MAX_TOTAL_BYTES)
    }catch(err){
      setError(err instanceof Error?err.message:'Medya dosyaları doğrulanamadı.')
      return
    }

    const oldPaths=picked.filter(x=>x.status==='ready').map(x=>x.path)
    if(oldPaths.length)await removeUploaded(oldPaths)
    picked.forEach(x=>URL.revokeObjectURL(x.url))

    const supabase=createClient()
    const {data:{user}}=await supabase.auth.getUser()
    if(!user){setPicked([]);setError('Medya yüklemek için yeniden giriş yapın.');return}

    const draft=crypto.randomUUID()
    const initial:Picked[]=files.map(file=>({
      file,url:URL.createObjectURL(file),path:'',mediaType:'document',status:'uploading'
    }))
    setPicked(initial)

    const uploadedPaths:string[]=[]
    try{
      for(let i=0;i<files.length;i++){
        if(generation!==uploadGeneration.current)throw new Error('Yükleme değiştirildi.')
        const file=files[i]
        const header=new Uint8Array(await file.slice(0,16).arrayBuffer())
        const sniffed=sniffMediaMime(header)
        const mediaType=sniffed?mediaKindForMime(sniffed):null
        if(!sniffed||sniffed!==file.type||!mediaType||!MEDIA_ALLOWED_MIME.includes(sniffed)){
          throw new Error(file.name+': dosya içeriği veya türü desteklenmiyor.')
        }
        if(file.size>MEDIA_MAX_FILE_BYTES)throw new Error(file.name+': dosya başına 25 MB sınırı aşılıyor.')
        const path=user.id+'/draft-'+draft+'/'+String(i).padStart(2,'0')+'-'+crypto.randomUUID()+'-'+safeMediaFilename(file.name)
        const {error:uploadError}=await supabase.storage.from(bucket).upload(path,file,{contentType:file.type,upsert:false,cacheControl:'3600'})
        if(uploadError)throw uploadError
        uploadedPaths.push(path)
        const ready:Picked={...initial[i],path,mediaType,status:'ready'}
        setPicked(current=>current.map((x,n)=>n===i?ready:x))
      }
    }catch(err){
      await removeUploaded(uploadedPaths)
      if(generation===uploadGeneration.current){
        setPicked(current=>current.map(x=>({...x,status:'error'})))
        setError(err instanceof Error?err.message:'Medya yüklenemedi.')
      }
    }
  }


  async function addCameraFile(file:File){
    setError('')
    const nextFiles=[...picked.filter(x=>x.status==='ready').map(x=>x.file),file]
    try{
      assertMediaEnvelope(nextFiles,maxFiles,MEDIA_MAX_TOTAL_BYTES)
    }catch(err){
      setError(err instanceof Error?err.message:'Video eklenemedi.')
      return
    }

    const header=new Uint8Array(await file.slice(0,16).arrayBuffer())
    const sniffed=sniffMediaMime(header)
    const mediaType=sniffed?mediaKindForMime(sniffed):null
    if(!sniffed||sniffed!==file.type||mediaType!=='video'||!MEDIA_ALLOWED_MIME.includes(sniffed)){
      setError('Kamera videosunun gerçek içeriği doğrulanamadı.')
      return
    }
    if(file.size>MEDIA_MAX_FILE_BYTES){
      setError('Kamera videosu dosya başına 25 MB sınırını aşıyor.')
      return
    }

    const supabase=createClient()
    const {data:{user}}=await supabase.auth.getUser()
    if(!user){setError('Video yüklemek için yeniden giriş yapın.');return}

    const generation=uploadGeneration.current
    const path=user.id+'/draft-'+crypto.randomUUID()+'/'+String(picked.length).padStart(2,'0')+'-'+crypto.randomUUID()+'-'+safeMediaFilename(file.name)
    const temp:Picked={file,url:URL.createObjectURL(file),path:'',mediaType:'video',status:'uploading'}
    setPicked(current=>[...current,temp])

    const {error:uploadError}=await supabase.storage.from(bucket).upload(path,file,{contentType:file.type,upsert:false,cacheControl:'3600'})
    if(generation!==uploadGeneration.current){
      await removeUploaded([path])
      return
    }
    if(uploadError){
      setPicked(current=>current.map(x=>x===temp?{...x,status:'error',error:uploadError.message}:x))
      setError(uploadError.message||'Kamera videosu yüklenemedi.')
      return
    }
    setPicked(current=>current.map(x=>x===temp?{...x,path,status:'ready'}:x))
  }

  function clear(){
    uploadGeneration.current++
    const paths=picked.filter(x=>x.status==='ready').map(x=>x.path)
    void removeUploaded(paths)
    picked.forEach(x=>URL.revokeObjectURL(x.url))
    setPicked([])
    setError('')
  }

  return <div className="media-picker" ref={rootRef}>
    <CameraVideoRecorder
      onCaptured={addCameraFile}
      initialFacing={bucket==='opportunity-media'?'environment':'user'}
      maxSeconds={60}
      disabled={uploading||picked.length>=maxFiles}
    />
    <div className="media-choice-divider"><span>veya</span></div>
    <label className="media-drop">
      <input type="file" multiple accept={MEDIA_ALLOWED_MIME.join(',')} onChange={change}/>
      <span className="media-drop-icon">⇧</span>
      <b>Görsel, video veya PDF seçin</b>
      <small>En fazla {maxFiles} dosya · dosya başına 25 MB · toplam 80 MB · dosyalar doğrudan güvenli depolamaya yüklenir</small>
    </label>
    {picked.filter(x=>x.status==='ready').map(x=><span key={x.path}>
      <input type="hidden" name="media_paths" value={x.path}/>
      <input type="hidden" name="media_types" value={x.mediaType}/>
    </span>)}
    {!!picked.length&&<>
      <div className="media-preview-grid">
        {picked.map((x,i)=><div className="media-preview" key={x.file.name+'-'+i}>
          {x.file.type.startsWith('image/')
            ?<img src={x.url} alt=""/>
            :x.file.type.startsWith('video/')
              ?<video src={x.url} muted preload="metadata" controls/>
              :<div className="media-file-tile">PDF</div>}
          <span>{i===0?'Kapak':'Medya '+(i+1)}</span>
          <small>{x.file.name}</small>
          <small>{x.status==='uploading'?'Yükleniyor…':x.status==='ready'?'Hazır':'Hata'}</small>
        </div>)}
      </div>
      <div className="media-picker-meta">{picked.length} dosya · {(total/1024/1024).toFixed(1)} MB {uploading?'· yükleme sürüyor':'· yükleme tamamlandı'}</div>
      <button className="btn ghost" type="button" onClick={clear} disabled={uploading}>Medyayı Temizle</button>
    </>}
    {error&&<p role="alert" className="error">{error}</p>}
  </div>
}
