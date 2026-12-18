'use client'

import {useEffect,useRef,useState} from 'react'

type Facing='user'|'environment'

function pickRecorderMime(){
  if(typeof MediaRecorder==='undefined')return ''
  const candidates=['video/mp4','video/webm;codecs=vp8,opus','video/webm;codecs=vp8','video/webm']
  return candidates.find(type=>MediaRecorder.isTypeSupported(type))||''
}

function normalizedMime(value:string){
  return value.toLowerCase().startsWith('video/mp4')?'video/mp4':'video/webm'
}

export default function CameraVideoRecorder({
  onCaptured,
  initialFacing='user',
  maxSeconds=60,
  disabled=false
}:{
  onCaptured:(file:File)=>void|Promise<void>
  initialFacing?:Facing
  maxSeconds?:number
  disabled?:boolean
}){
  const videoRef=useRef<HTMLVideoElement|null>(null)
  const streamRef=useRef<MediaStream|null>(null)
  const recorderRef=useRef<MediaRecorder|null>(null)
  const chunksRef=useRef<Blob[]>([])
  const timerRef=useRef<ReturnType<typeof setTimeout>|null>(null)
  const [facing,setFacing]=useState<Facing>(initialFacing)
  const [open,setOpen]=useState(false)
  const [recording,setRecording]=useState(false)
  const [captured,setCaptured]=useState<File|null>(null)
  const [preview,setPreview]=useState('')
  const [error,setError]=useState('')

  function stopStream(){
    if(timerRef.current){clearTimeout(timerRef.current);timerRef.current=null}
    streamRef.current?.getTracks().forEach(track=>track.stop())
    streamRef.current=null
    if(videoRef.current)videoRef.current.srcObject=null
  }

  useEffect(()=>()=>{stopStream();if(preview)URL.revokeObjectURL(preview)},[preview])

  async function openCamera(nextFacing=facing){
    setError('')
    if(!navigator.mediaDevices?.getUserMedia||typeof MediaRecorder==='undefined'){
      setError('Bu tarayıcı WEONDU içinden doğrudan video kaydını desteklemiyor. Aşağıdaki video seçme alanından telefon kamerasını veya galeriyi kullanabilirsiniz.')
      return
    }
    stopStream()
    try{
      const stream=await navigator.mediaDevices.getUserMedia({
        video:{facingMode:{ideal:nextFacing},width:{ideal:1280},height:{ideal:720}},
        audio:true
      })
      streamRef.current=stream
      setFacing(nextFacing)
      setOpen(true)
      requestAnimationFrame(()=>{if(videoRef.current){videoRef.current.srcObject=stream;void videoRef.current.play()}})
    }catch(err){
      setError(err instanceof Error?err.message:'Kameraya erişilemedi. Kamera ve mikrofon iznini kontrol edin.')
    }
  }

  function startRecording(){
    const stream=streamRef.current
    if(!stream)return
    setError('')
    const mime=pickRecorderMime()
    if(!mime){setError('Bu tarayıcı desteklenen video kayıt biçimini sağlayamıyor.');return}
    chunksRef.current=[]
    try{
      const recorder=new MediaRecorder(stream,{
        mimeType:mime,
        videoBitsPerSecond:2000000,
        audioBitsPerSecond:96000
      })
      recorderRef.current=recorder
      recorder.ondataavailable=event=>{if(event.data.size)chunksRef.current.push(event.data)}
      recorder.onerror=()=>setError('Video kaydı sırasında hata oluştu.')
      recorder.onstop=()=>{
        const type=normalizedMime(recorder.mimeType||mime)
        const blob=new Blob(chunksRef.current,{type})
        if(!blob.size){setError('Video kaydı oluşturulamadı.');return}
        const extension=type==='video/mp4'?'mp4':'webm'
        const file=new File([blob],'weondu-camera-'+Date.now()+'.'+extension,{type,lastModified:Date.now()})
        if(preview)URL.revokeObjectURL(preview)
        setCaptured(file)
        setPreview(URL.createObjectURL(file))
        setRecording(false)
        stopStream()
        setOpen(false)
      }
      recorder.start(1000)
      setRecording(true)
      timerRef.current=setTimeout(()=>{
        if(recorder.state==='recording')recorder.stop()
      },Math.max(10,Math.min(maxSeconds,180))*1000)
    }catch(err){
      setError(err instanceof Error?err.message:'Video kaydı başlatılamadı.')
    }
  }

  function stopRecording(){
    if(recorderRef.current?.state==='recording')recorderRef.current.stop()
  }

  async function useVideo(){
    if(!captured)return
    await onCaptured(captured)
    setCaptured(null)
    if(preview)URL.revokeObjectURL(preview)
    setPreview('')
  }

  async function retry(){
    setCaptured(null)
    if(preview)URL.revokeObjectURL(preview)
    setPreview('')
    await openCamera(facing)
  }

  if(captured&&preview)return <div className="camera-recorder">
    <div className="media-preview-grid">
      <div className="media-preview">
        <video src={preview} controls playsInline preload="metadata"/>
        <span>Yeni çekilen video</span>
        <small>{Math.max(1,Math.round(captured.size/1024/1024))} MB</small>
      </div>
    </div>
    <div className="actions">
      <button type="button" className="btn gold" onClick={useVideo} disabled={disabled}>Videoyu Kullan</button>
      <button type="button" className="btn ghost" onClick={retry} disabled={disabled}>Tekrar Çek</button>
    </div>
    {error&&<p role="alert" className="error">{error}</p>}
  </div>

  return <div className="camera-recorder">
    {!open&&<div className="actions">
      <button type="button" className="btn navy" onClick={()=>openCamera(initialFacing)} disabled={disabled}>Videoyu Şimdi Çek</button>
      <button type="button" className="btn ghost" onClick={()=>openCamera(initialFacing==='user'?'environment':'user')} disabled={disabled}>{initialFacing==='user'?'Arka Kamerayı Aç':'Ön Kamerayı Aç'}</button>
    </div>}
    {open&&<>
      <div className="camera-live-preview">
        <video ref={videoRef} autoPlay muted playsInline/>
      </div>
      <div className="actions">
        {!recording
          ?<button type="button" className="btn gold" onClick={startRecording}>Kaydı Başlat</button>
          :<button type="button" className="btn danger" onClick={stopRecording}>Kaydı Bitir</button>}
        {!recording&&<button type="button" className="btn ghost" onClick={()=>openCamera(facing==='user'?'environment':'user')}>Kamerayı Değiştir</button>}
        {!recording&&<button type="button" className="btn ghost" onClick={()=>{stopStream();setOpen(false)}}>Kapat</button>}
      </div>
      <small className="muted">En fazla {maxSeconds} saniye. Kayıt yalnız siz “Videoyu Kullan” dediğinizde yüklenir.</small>
    </>}
    {error&&<p role="alert" className="error">{error}</p>}
  </div>
}
