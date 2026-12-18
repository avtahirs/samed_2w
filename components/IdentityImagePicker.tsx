'use client'

import {useRef,useState,type ChangeEvent} from 'react'
import {createClient} from '@/lib/supabase/client'
import {safeMediaFilename,sniffMediaMime} from '@/lib/media'

const MAX_BYTES=5*1024*1024
const ALLOWED=new Set(['image/jpeg','image/png','image/webp'])

export default function IdentityImagePicker({
  currentUrl,
  currentPath,
  kind,
  companyId
}:{
  currentUrl?:string|null
  currentPath?:string|null
  kind:'person'|'company'
  companyId?:string|null
}){
  const [preview,setPreview]=useState(currentUrl||'')
  const [path,setPath]=useState(currentPath||'')
  const [busy,setBusy]=useState(false)
  const [error,setError]=useState('')
  const inputRef=useRef<HTMLInputElement|null>(null)

  async function choose(e:ChangeEvent<HTMLInputElement>){
    const file=e.target.files?.[0]
    e.target.value=''
    if(!file)return
    setError('')
    if(file.size>MAX_BYTES){setError('Görsel 5 MB sınırını aşıyor.');return}
    if(!ALLOWED.has(file.type)){setError('Yalnız JPG, PNG veya WebP yüklenebilir.');return}
    const bytes=new Uint8Array(await file.slice(0,16).arrayBuffer())
    const sniffed=sniffMediaMime(bytes)
    if(!sniffed||sniffed!==file.type||!ALLOWED.has(sniffed)){
      setError('Görsel dosyasının gerçek içeriği doğrulanamadı.')
      return
    }

    setBusy(true)
    try{
      const supabase=createClient()
      const {data:{user}}=await supabase.auth.getUser()
      if(!user)throw new Error('Görsel yüklemek için yeniden giriş yapın.')
      const folder=kind==='company'
        ?'company-'+(companyId||'unknown')
        :'profile'
      const uploadPath=user.id+'/'+folder+'/'+crypto.randomUUID()+'-'+safeMediaFilename(file.name)
      const {error:uploadError}=await supabase.storage.from('profile-media').upload(uploadPath,file,{
        contentType:file.type,
        cacheControl:'3600',
        upsert:false
      })
      if(uploadError)throw uploadError
      const {data:{publicUrl}}=supabase.storage.from('profile-media').getPublicUrl(uploadPath)
      setPath(uploadPath)
      setPreview(publicUrl)
    }catch(err){
      setError(err instanceof Error?err.message:'Görsel yüklenemedi.')
    }finally{
      setBusy(false)
    }
  }

  function removeSelection(){
    setPath('')
    setPreview('')
  }

  return <div className={'identity-image-picker '+kind}>
    <div className="identity-image-preview">
      {preview
        ?<img src={preview} alt={kind==='person'?'Profil fotoğrafı önizlemesi':'Şirket logosu önizlemesi'}/>
        :<div className="identity-image-empty">{kind==='person'?'Fotoğraf':'Logo'}</div>}
    </div>
    <input ref={inputRef} type="file" accept="image/jpeg,image/png,image/webp" onChange={choose} hidden/>
    <input type="hidden" name="image_path" value={path}/>
    <div className="identity-image-controls">
      <button type="button" className="btn secondary" onClick={()=>inputRef.current?.click()} disabled={busy}>
        {busy?'Yükleniyor…':preview?(kind==='person'?'Fotoğrafı Değiştir':'Logoyu Değiştir'):(kind==='person'?'Fotoğraf Yükle':'Logo Yükle')}
      </button>
      {preview&&<button type="button" className="btn ghost" onClick={removeSelection} disabled={busy}>Kaldır</button>}
    </div>
    <small>JPG, PNG veya WebP · en fazla 5 MB</small>
    {error&&<p className="error" role="alert">{error}</p>}
  </div>
}
